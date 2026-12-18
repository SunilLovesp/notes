import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models/models.dart';

/// Schedules system notifications for task reminders.
abstract class ReminderScheduler {
  /// Asks for notification permission. Returns whether reminders can be delivered.
  Future<bool> requestPermission();

  /// Makes the scheduled notification match the task: scheduled when it has a future reminder
  /// and isn't done, cancelled otherwise.
  Future<void> sync(TaskItem task);

  Future<void> cancel(String taskId);

  /// Re-syncs every task (at startup), dropping notifications for tasks that no longer exist.
  Future<void> syncAll(List<TaskItem> tasks);
}

/// Used in tests and on platforms without notifications.
class NoopReminderScheduler implements ReminderScheduler {
  final scheduled = <String>{};

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> sync(TaskItem t) async {
    if (_shouldSchedule(t)) {
      scheduled.add(t.id);
    } else {
      scheduled.remove(t.id);
    }
  }

  @override
  Future<void> cancel(String taskId) async => scheduled.remove(taskId);

  @override
  Future<void> syncAll(List<TaskItem> tasks) async {
    scheduled.clear();
    for (final t in tasks) {
      await sync(t);
    }
  }
}

bool _shouldSchedule(TaskItem t) => !t.done && t.reminder != null && t.reminder!.isAfter(DateTime.now());

/// Stable 31-bit notification id for a task id (FNV-1a).
int notificationIdFor(String taskId) {
  var h = 0x811c9dc5;
  for (final c in taskId.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h & 0x7FFFFFFF;
}

/// Delivers reminders with flutter_local_notifications.
class LocalReminderScheduler implements ReminderScheduler {
  LocalReminderScheduler({this.onOpenTask});

  /// Called with the task id when the user taps a reminder.
  final void Function(String taskId)? onOpenTask;

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  Future<void> init() async {
    tzdata.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (e) {
      debugPrint('Could not resolve local time zone, using UTC: $e');
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        // Permission is requested when the user first sets a reminder, not at launch.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        macOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (r) {
        final id = r.payload;
        if (id != null) onOpenTask?.call(id);
      },
    );
    _ready = true;

    // A reminder tapped while the app was closed launches it; open that task once ready.
    final launch = await _plugin.getNotificationAppLaunchDetails();
    final payload = launch?.notificationResponse?.payload;
    if ((launch?.didNotificationLaunchApp ?? false) && payload != null) onOpenTask?.call(payload);
  }

  @override
  Future<bool> requestPermission() async {
    if (!_ready) return false;
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) return await ios.requestPermissions(alert: true, sound: true, badge: false) ?? false;
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) return await android.requestNotificationsPermission() ?? false;
    return true;
  }

  @override
  Future<void> sync(TaskItem t) async {
    if (!_ready) return;
    final id = notificationIdFor(t.id);
    await _plugin.cancel(id: id);
    if (!_shouldSchedule(t)) return;
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: t.title,
        body: t.due != null ? 'Due ${_dueLabel(t.due!)}' : 'Reminder',
        scheduledDate: tz.TZDateTime.from(t.reminder!, tz.local),
        notificationDetails: const NotificationDetails(
          iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true, presentBanner: true),
          android: AndroidNotificationDetails('reminders', 'Task reminders', importance: Importance.high),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: t.id,
      );
    } catch (e) {
      debugPrint('Could not schedule reminder: $e');
    }
  }

  static String _dueLabel(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = DateTime(d.year, d.month, d.day).difference(today).inDays;
    if (diff == 0) return 'today';
    if (diff == 1) return 'tomorrow';
    return '${d.month}/${d.day}';
  }

  @override
  Future<void> cancel(String taskId) async {
    if (_ready) await _plugin.cancel(id: notificationIdFor(taskId));
  }

  @override
  Future<void> syncAll(List<TaskItem> tasks) async {
    if (!_ready) return;
    final wanted = {for (final t in tasks.where(_shouldSchedule)) notificationIdFor(t.id)};
    for (final p in await _plugin.pendingNotificationRequests()) {
      if (!wanted.contains(p.id)) await _plugin.cancel(id: p.id);
    }
    for (final t in tasks) {
      if (_shouldSchedule(t)) await sync(t);
    }
  }
}
