import '../core/log.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models/models.dart';

/// One reminder to deliver: a task's or a note's.
class Reminder {
  const Reminder({
    required this.key,
    required this.title,
    required this.body,
    required this.when,
    this.repeat = RepeatRule.none,
    required this.isTask,
  });

  /// `task:ID` or `note:ID`.
  final String key;
  final String title;
  final String body;
  final DateTime when;
  final RepeatRule repeat;
  final bool isTask;

  /// The first delivery time that is still in the future (repeating reminders roll forward).
  DateTime? get nextFire {
    final now = DateTime.now();
    if (when.isAfter(now)) return when;
    if (repeat == RepeatRule.none) return null;
    var t = when;
    for (var i = 0; i < 5000 && !t.isAfter(now); i++) {
      t = repeat.next(t);
    }
    return t.isAfter(now) ? t : null;
  }
}

/// User preferences that shape notifications.
class NotificationPrefs {
  const NotificationPrefs({this.enabled = true, this.sound = true, this.snoozeMinutes = 10});
  final bool enabled;
  final bool sound;
  final int snoozeMinutes;
}

/// Schedules system notifications for reminders.
abstract class ReminderScheduler {
  Future<bool> requestPermission();

  /// Whether the user has allowed notifications (null if unknown).
  Future<bool?> permissionGranted();

  /// Schedules [r] (replacing any earlier version), or cancels it when [r] is null.
  Future<void> sync(String key, Reminder? r);

  /// Replaces every scheduled reminder with [all].
  Future<void> syncAll(List<Reminder> all);

  Future<void> showTest();
}

/// Used in tests and where notifications aren't available.
class NoopReminderScheduler implements ReminderScheduler {
  final scheduled = <String, Reminder>{};

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<bool?> permissionGranted() async => true;

  @override
  Future<void> sync(String key, Reminder? r) async {
    if (r != null && r.nextFire != null) {
      scheduled[key] = r;
    } else {
      scheduled.remove(key);
    }
  }

  @override
  Future<void> syncAll(List<Reminder> all) async {
    scheduled.clear();
    for (final r in all) {
      await sync(r.key, r);
    }
  }

  @override
  Future<void> showTest() async {}
}

/// Stable 31-bit notification id for a reminder key (FNV-1a). [slot] separates the five
/// notifications used for "weekdays" repeats.
int notificationIdFor(String key, [int slot = 0]) {
  var h = 0x811c9dc5;
  for (final c in '$key#$slot'.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h & 0x7FFFFFFF;
}

const _taskCategory = 'task';
const _noteCategory = 'note';
const actionDone = 'done';
const actionSnooze = 'snooze';
const prefSnoozeMinutes = 'notifSnoozeMinutes';
const prefSound = 'notifSound';

final _plugin = FlutterLocalNotificationsPlugin();

InitializationSettings _settings() {
  final darwin = DarwinInitializationSettings(
    // Permission is requested when the user first sets a reminder, not at launch.
    requestAlertPermission: false,
    requestBadgePermission: false,
    requestSoundPermission: false,
    notificationCategories: [
      DarwinNotificationCategory(
        _taskCategory,
        actions: [
          DarwinNotificationAction.plain(actionDone, 'Mark as Done'),
          DarwinNotificationAction.plain(actionSnooze, 'Snooze'),
        ],
      ),
      DarwinNotificationCategory(_noteCategory, actions: [DarwinNotificationAction.plain(actionSnooze, 'Snooze')]),
    ],
  );
  return InitializationSettings(
    iOS: darwin,
    macOS: darwin,
    android: const AndroidInitializationSettings('@mipmap/ic_launcher'),
  );
}

Future<void> _initTimeZone() async {
  tzdata.initializeTimeZones();
  try {
    final zone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(zone.identifier));
  } catch (e) {
    logError('Could not resolve local time zone, using UTC', e);
  }
}

NotificationDetails _details({required bool isTask, required bool sound}) => NotificationDetails(
  iOS: DarwinNotificationDetails(
    presentAlert: true,
    presentBanner: true,
    presentSound: sound,
    categoryIdentifier: isTask ? _taskCategory : _noteCategory,
  ),
  android: const AndroidNotificationDetails('reminders', 'Reminders', importance: Importance.high),
);

/// Payloads carry the reminder key plus its text so a snoozed copy can be shown again.
String _encodePayload(String key, String title, String body) => jsonEncode({'k': key, 't': title, 'b': body});

({String key, String title, String body})? decodePayload(String? p) {
  if (p == null) return null;
  try {
    final j = jsonDecode(p) as Map<String, Object?>;
    return (key: j['k'] as String, title: j['t'] as String? ?? 'Reminder', body: j['b'] as String? ?? '');
  } catch (_) {
    // Older versions stored a bare task id.
    return (key: p.contains(':') ? p : 'task:$p', title: 'Reminder', body: '');
  }
}

/// Snoozes a delivered reminder: shows it again after the user's snooze length.
Future<void> _snooze(NotificationResponse r, {int? minutes, bool? sound}) async {
  final prefs = await SharedPreferences.getInstance();
  final m = minutes ?? prefs.getInt(prefSnoozeMinutes) ?? 10;
  final s = sound ?? prefs.getBool(prefSound) ?? true;
  final p = decodePayload(r.payload);
  if (p == null) return;
  final key = p.key;
  await _plugin.zonedSchedule(
    id: notificationIdFor(key, 9),
    title: p.title,
    body: p.body.isEmpty ? 'Snoozed' : p.body,
    scheduledDate: tz.TZDateTime.now(tz.local).add(Duration(minutes: m)),
    notificationDetails: _details(isTask: key.startsWith('task:'), sound: s),
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    payload: r.payload,
  );
}

/// Actions chosen while the app isn't running are queued as small files and applied by the
/// app the next time it starts or comes to the foreground.
abstract final class PendingActions {
  static Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationSupportDirectory()).path}/pending_actions');
    await d.create(recursive: true);
    return d;
  }

  static Future<void> add(String action, String key) async {
    final d = await _dir();
    final tmp = File('${d.path}/.${DateTime.now().microsecondsSinceEpoch}.tmp');
    await tmp.writeAsString(jsonEncode({'action': action, 'key': key}), flush: true);
    await tmp.rename(tmp.path.replaceFirst('/.', '/').replaceFirst('.tmp', '.json'));
  }

  /// Returns queued actions in order and removes them.
  static Future<List<(String, String)>> drain() async {
    final d = await _dir();
    final files = (await d.list().toList()).whereType<File>().where((f) => f.path.endsWith('.json')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    final out = <(String, String)>[];
    for (final f in files) {
      try {
        final j = jsonDecode(await f.readAsString()) as Map<String, Object?>;
        out.add((j['action'] as String, j['key'] as String));
      } catch (_) {}
      await f.delete();
    }
    return out;
  }
}

/// Runs in a background isolate when a notification action is chosen while the app is closed.
@pragma('vm:entry-point')
Future<void> notificationBackgroundHandler(NotificationResponse r) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await _initTimeZone();
  await _plugin.initialize(settings: _settings());
  if (r.actionId == actionSnooze) {
    await _snooze(r);
  } else if (r.actionId == actionDone) {
    final p = decodePayload(r.payload);
    if (p != null) await PendingActions.add(actionDone, p.key);
  }
}

/// Delivers reminders with flutter_local_notifications.
class LocalReminderScheduler implements ReminderScheduler {
  LocalReminderScheduler({required this.onOpen, required this.onComplete});

  /// Called with a reminder key ("task:…"/"note:…") when the user taps a notification.
  final void Function(String key) onOpen;

  /// Called when "Mark as Done" is chosen while the app is running.
  final void Function(String key) onComplete;

  NotificationPrefs prefs = const NotificationPrefs();
  bool _ready = false;

  Future<void> init() async {
    await _initTimeZone();
    await _plugin.initialize(
      settings: _settings(),
      onDidReceiveNotificationResponse: _handle,
      onDidReceiveBackgroundNotificationResponse: notificationBackgroundHandler,
    );
    _ready = true;
    final launch = await _plugin.getNotificationAppLaunchDetails();
    final response = launch?.notificationResponse;
    if ((launch?.didNotificationLaunchApp ?? false) && response != null) _handle(response);
  }

  void _handle(NotificationResponse r) {
    final key = decodePayload(r.payload)?.key;
    if (key == null) return;
    switch (r.actionId) {
      case actionSnooze:
        _snooze(r, minutes: prefs.snoozeMinutes, sound: prefs.sound);
      case actionDone:
        onComplete(key);
      default:
        onOpen(key);
    }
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
  Future<bool?> permissionGranted() async {
    if (!_ready) return null;
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    final opts = await ios?.checkPermissions();
    return opts?.isEnabled;
  }

  Future<void> _cancelKey(String key) async {
    for (var slot = 0; slot < 6; slot++) {
      await _plugin.cancel(id: notificationIdFor(key, slot));
    }
  }

  @override
  Future<void> sync(String key, Reminder? r) async {
    if (!_ready) return;
    await _cancelKey(key);
    if (r == null || !prefs.enabled) return;
    final first = r.nextFire;
    if (first == null) return;
    final details = _details(isTask: r.isTask, sound: prefs.sound);
    Future<void> schedule(int slot, DateTime at, DateTimeComponents? match) async {
      try {
        await _plugin.zonedSchedule(
          id: notificationIdFor(key, slot),
          title: r.title,
          body: r.body,
          scheduledDate: tz.TZDateTime.from(at, tz.local),
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: match,
          payload: _encodePayload(key, r.title, r.body),
        );
      } catch (e) {
        logError('Could not schedule reminder', e);
      }
    }

    switch (r.repeat) {
      case RepeatRule.none:
        await schedule(0, first, null);
      case RepeatRule.daily:
        await schedule(0, first, DateTimeComponents.time);
      case RepeatRule.weekly:
        await schedule(0, first, DateTimeComponents.dayOfWeekAndTime);
      case RepeatRule.monthly:
        await schedule(0, first, DateTimeComponents.dayOfMonthAndTime);
      case RepeatRule.yearly:
        await schedule(0, first, DateTimeComponents.dateAndTime);
      case RepeatRule.weekdays:
        // One weekly notification per weekday.
        var d = first;
        for (var i = 0; i < 5; i++) {
          await schedule(i + 1, d, DateTimeComponents.dayOfWeekAndTime);
          d = RepeatRule.weekdays.next(d);
        }
    }
  }

  @override
  Future<void> syncAll(List<Reminder> all) async {
    if (!_ready) return;
    await _plugin.cancelAll();
    for (final r in all) {
      await sync(r.key, r);
    }
  }

  @override
  Future<void> showTest() async {
    if (!_ready) return;
    await _plugin.zonedSchedule(
      id: 7,
      title: 'Reminders are working',
      body: 'This is how your reminders will look.',
      scheduledDate: tz.TZDateTime.now(tz.local).add(const Duration(seconds: 5)),
      notificationDetails: _details(isTask: false, sound: prefs.sound),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }
}
