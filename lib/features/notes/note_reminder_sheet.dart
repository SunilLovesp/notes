import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../state/settings_store.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// Sets, changes or removes a note's reminder (optionally repeating).
Future<void> showNoteReminderSheet(BuildContext context, Note note) =>
    showAppSheet(context, builder: (_) => _NoteReminderSheet(note: note));

class _NoteReminderSheet extends StatefulWidget {
  const _NoteReminderSheet({required this.note});
  final Note note;

  @override
  State<_NoteReminderSheet> createState() => _NoteReminderSheetState();
}

class _NoteReminderSheetState extends State<_NoteReminderSheet> {
  late DateTime? _when = widget.note.reminder;
  late RepeatRule _repeat = widget.note.reminderRepeat;
  bool _denied = false;

  Future<void> _pick() async {
    final c = context.colors;
    var value = _when ?? DateTime.now().add(const Duration(hours: 1));
    final ok = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (ctx) => Container(
        height: 320,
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
                  mode: CupertinoDatePickerMode.dateAndTime,
                  initialDateTime: DateTime(
                    value.year,
                    value.month,
                    value.day,
                    value.hour,
                    value.minute - value.minute % 5,
                  ),
                  minuteInterval: 5,
                  onDateTimeChanged: (d) => value = d,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok == true) setState(() => _when = value);
  }

  Future<void> _save() async {
    final store = context.read<WorkspaceStore>();
    store.setNoteReminder(widget.note, _when, repeat: _repeat);
    Haptics.medium();
    if (_when != null) {
      final granted = await store.reminders.requestPermission();
      if (!granted && mounted) {
        setState(() => _denied = true);
        return;
      }
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final settings = context.watch<SettingsStore>();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final evening = DateTime(now.year, now.month, now.day, 18);
    final presets = <(String, DateTime)>[
      if (evening.isAfter(now.add(const Duration(minutes: 30)))) ('This evening', evening),
      ('Tomorrow', settings.reminderOn(today.add(const Duration(days: 1)))),
      ('Next week', settings.reminderOn(today.add(Duration(days: 8 - today.weekday)))),
    ];

    Widget chip(String label, bool selected, VoidCallback onTap, {IconData? icon}) => Pressable(
      semanticLabel: label,
      onTap: () {
        Haptics.selection();
        onTap();
      },
      haptic: false,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : c.card,
          borderRadius: BorderRadius.circular(AppRadius.chip),
          border: Border.all(color: selected ? c.accent : c.cardBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: selected ? c.accent : c.inkSecondary),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: AppType.subhead.copyWith(
                color: selected ? c.accent : c.ink,
                fontWeight: selected ? FontWeight.w600 : null,
              ),
            ),
          ],
        ),
      ),
    );

    final custom = _when != null && !presets.any((p) => p.$2 == _when);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Remind me', style: AppType.title2.copyWith(color: c.ink)),
            const SizedBox(height: 4),
            Text(
              'Get a notification about "${widget.note.displayTitle}".',
              style: AppType.subhead.copyWith(color: c.inkSecondary),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, at) in presets)
                  chip('$label · ${Fmt.time(at)}', _when == at, () => setState(() => _when = at)),
                chip(
                  custom ? Fmt.dayAndTime(_when!) : 'Pick date & time…',
                  custom,
                  _pick,
                  icon: CupertinoIcons.calendar,
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text('REPEAT', style: AppType.overline.copyWith(color: c.inkTertiary)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in RepeatRule.values) chip(r.label, _repeat == r, () => setState(() => _repeat = r)),
              ],
            ),
            if (_denied)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'Notifications are off for this app. Turn them on in Settings to get reminders.',
                  style: AppType.footnote.copyWith(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 22),
            PrimaryButton(label: 'Save reminder', icon: CupertinoIcons.bell, onPressed: _when == null ? null : _save),
            if (widget.note.reminder != null)
              Center(
                child: CupertinoButton(
                  onPressed: () {
                    context.read<WorkspaceStore>().setNoteReminder(widget.note, null);
                    Navigator.pop(context);
                  },
                  child: Text(
                    'Remove reminder',
                    style: AppType.body.copyWith(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
