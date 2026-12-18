import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/format.dart';
import '../../core/haptics.dart';
import '../../state/settings_store.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../widgets/common.dart';

/// Notification preferences in Settings.
class NotificationSettingsSection extends StatefulWidget {
  const NotificationSettingsSection({super.key});

  @override
  State<NotificationSettingsSection> createState() => _NotificationSettingsSectionState();
}

class _NotificationSettingsSectionState extends State<NotificationSettingsSection> with WidgetsBindingObserver {
  bool? _granted;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Re-check after returning from the system Settings app.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final g = await context.read<WorkspaceStore>().reminders.permissionGranted();
    if (mounted) setState(() => _granted = g);
  }

  Future<void> _pickTime(SettingsStore s) async {
    final c = context.colors;
    var value = DateTime(2000, 1, 1, s.defaultReminderHour, s.defaultReminderMinute);
    final ok = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (ctx) => Container(
        height: 300,
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Row(
                children: [
                  CupertinoButton(child: const Text('Cancel'), onPressed: () => Navigator.pop(ctx, false)),
                  const Spacer(),
                  CupertinoButton(
                    child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w600)),
                    onPressed: () => Navigator.pop(ctx, true),
                  ),
                ],
              ),
              Expanded(
                child: CupertinoDatePicker(
                  mode: CupertinoDatePickerMode.time,
                  initialDateTime: value,
                  minuteInterval: 5,
                  onDateTimeChanged: (d) => value = d,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok == true) s.setNotificationPrefs(hour: value.hour, minute: value.minute);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.watch<SettingsStore>();
    final store = context.read<WorkspaceStore>();
    final time = Fmt.time(DateTime(2000, 1, 1, s.defaultReminderHour, s.defaultReminderMinute));

    return GroupedSection(
      header: 'Notifications',
      footer: _granted == false
          ? 'Notifications are turned off for this app in iOS Settings, so reminders can\'t be delivered.'
          : 'Reminders for tasks and notes. Notifications offer Snooze and, for tasks, Mark as Done.',
      children: [
        if (_granted == false)
          GroupedRow(
            icon: CupertinoIcons.bell_slash,
            iconColor: Theme.of(context).colorScheme.error,
            title: 'Allow notifications',
            onTap: () => launchUrl(Uri.parse('app-settings:')),
          ),
        GroupedRow(
          icon: CupertinoIcons.bell,
          title: 'Reminders',
          trailing: CupertinoSwitch(
            value: s.notificationsEnabled,
            activeTrackColor: c.accent,
            onChanged: (v) async {
              Haptics.selection();
              s.setNotificationPrefs(enabled: v);
              if (v) {
                await store.reminders.requestPermission();
                _check();
              }
            },
          ),
        ),
        GroupedRow(
          icon: CupertinoIcons.speaker_2,
          title: 'Sound',
          trailing: CupertinoSwitch(
            value: s.notificationSound,
            activeTrackColor: c.accent,
            onChanged: s.notificationsEnabled ? (v) => s.setNotificationPrefs(sound: v) : null,
          ),
        ),
        GroupedRow(icon: CupertinoIcons.clock, title: 'Default time', value: time, onTap: () => _pickTime(s)),
        GroupedRow(
          icon: CupertinoIcons.zzz,
          title: 'Snooze for',
          value: '${s.snoozeMinutes} min',
          onTap: () async {
            final m = await showCupertinoModalPopup<int>(
              context: context,
              builder: (ctx) => CupertinoActionSheet(
                title: const Text('Snooze length'),
                actions: [
                  for (final m in [5, 10, 15, 30, 60])
                    CupertinoActionSheetAction(
                      isDefaultAction: m == s.snoozeMinutes,
                      onPressed: () => Navigator.pop(ctx, m),
                      child: Text(m == 60 ? '1 hour' : '$m minutes'),
                    ),
                ],
                cancelButton: CupertinoActionSheetAction(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
              ),
            );
            if (m != null) s.setNotificationPrefs(snooze: m);
          },
        ),
        GroupedRow(
          icon: CupertinoIcons.paperplane,
          title: 'Send a test notification',
          onTap: () async {
            final ok = await store.reminders.requestPermission();
            await store.reminders.showTest();
            _check();
            if (context.mounted) {
              showAppSnackBar(
                context,
                ok ? 'Arriving in 5 seconds. Lock your phone to see it.' : 'Notifications are off',
              );
            }
          },
        ),
      ],
    );
  }
}
