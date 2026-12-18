import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../models/models.dart';
import '../../navigation.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/items.dart';

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
const _weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
const _weekdayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

int _words(Note n) => n.locked ? 0 : RegExp(r'\S+').allMatches(n.body).length;

/// Writing stats for the past 7 days (Notes Plus Home widget).
class WritingStatsCard extends StatelessWidget {
  const WritingStatsCard({super.key, required this.store, this.now});

  final WorkspaceStore store;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final today = _day(now ?? DateTime.now());
    final days = [for (var i = 6; i >= 0; i--) today.subtract(Duration(days: i))];
    final live = store.notes.where((n) => n.deletedAt == null).toList();

    int count(DateTime d) =>
        live.where((n) => _day(n.createdAt) == d).length +
        store.tasks.where((t) => t.done && t.completedAt != null && _day(t.completedAt!) == d).length;
    final perDay = [for (final d in days) count(d)];
    final maxDay = perDay.fold(1, (a, b) => a > b ? a : b);

    final weekStart = days.first;
    final notesThisWeek = live.where((n) => !n.createdAt.isBefore(weekStart)).length;
    final tasksThisWeek = store.tasks
        .where((t) => t.done && t.completedAt != null && !t.completedAt!.isBefore(weekStart))
        .length;
    final words = live.fold(0, (sum, n) => sum + _words(n));

    Widget stat(String value, String label) => Expanded(
      child: Semantics(
        label: '$value $label',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: AppType.title2.copyWith(color: c.ink, fontWeight: FontWeight.w700),
            ),
            Text(label, maxLines: 2, style: AppType.footnote.copyWith(color: c.inkSecondary)),
          ],
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                stat('$notesThisWeek', 'new notes this week'),
                stat('$tasksThisWeek', 'tasks done this week'),
                stat(_compact(words), 'words in your notes'),
              ],
            ),
            const SizedBox(height: 16),
            Semantics(
              label:
                  'Notes created and tasks completed per day: '
                  '${[for (var i = 0; i < 7; i++) '${_weekdays[days[i].weekday - 1]} ${perDay[i]}'].join(', ')}',
              excludeSemantics: true,
              child: SizedBox(
                height: 74,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < 7; i++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 300),
                                height: 4 + 46 * perDay[i] / maxDay,
                                decoration: BoxDecoration(
                                  color: days[i] == today ? c.accent : c.accent.withValues(alpha: 0.35),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _weekdays[days[i].weekday - 1],
                                textScaler: TextScaler.noScaling,
                                style: AppType.caption.copyWith(
                                  color: days[i] == today ? c.ink : c.inkTertiary,
                                  fontWeight: days[i] == today ? FontWeight.w700 : FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text('Notes created and tasks completed each day', style: AppType.caption.copyWith(color: c.inkTertiary)),
          ],
        ),
      ),
    );
  }

  static String _compact(int n) => n >= 10000 ? '${(n / 1000).toStringAsFixed(0)}k' : '$n';
}

/// The next 7 days of due tasks and note reminders (Notes Plus Home widget).
class WeekAgendaCard extends StatelessWidget {
  const WeekAgendaCard({super.key, required this.store, this.now});

  final WorkspaceStore store;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final today = _day(now ?? DateTime.now());
    final days = <(DateTime, List<(String, VoidCallback)>)>[];
    for (var i = 0; i < 7; i++) {
      final d = today.add(Duration(days: i));
      final items = <(String, VoidCallback)>[
        for (final t in store.tasks.where((t) => !t.done && t.due != null && _day(t.due!) == d))
          (t.title.isEmpty ? 'Untitled task' : t.title, () => openTask(context, t)),
        for (final n in store.notesWithReminders.where((n) => _day(store.nextNoteReminder(n)!) == d))
          ('${n.displayTitle} · ${Fmt.time(store.nextNoteReminder(n)!)}', () => openNote(context, n)),
      ];
      if (items.isNotEmpty) days.add((d, items));
    }
    if (days.isEmpty) {
      return const EmptyHint(icon: CupertinoIcons.calendar, message: 'Nothing due in the next 7 days.');
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
      child: AppCard(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            for (final (d, items) in days.take(5))
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 52,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            d == today ? 'Today' : _weekdayNames[d.weekday - 1],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.footnote.copyWith(
                              color: d == today ? c.accent : c.inkSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text('${d.day}', style: AppType.title3.copyWith(color: c.ink)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final (label, onTap) in items.take(3))
                            InkWell(
                              onTap: onTap,
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 3),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppType.subhead.copyWith(color: c.ink),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          if (items.length > 3)
                            Text('+${items.length - 3} more', style: AppType.footnote.copyWith(color: c.inkTertiary)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A note from more than a month ago, a different one each day (Notes Plus Home widget).
class RediscoverCard extends StatelessWidget {
  const RediscoverCard({super.key, required this.store, this.now});

  final WorkspaceStore store;
  final DateTime? now;

  static Note? pick(WorkspaceStore store, DateTime now) {
    final cutoff = now.subtract(const Duration(days: 30));
    final old = store.notes.where((n) => n.isActive && !n.locked && !n.isEmpty && n.updatedAt.isBefore(cutoff)).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    if (old.isEmpty) return null;
    final dayNumber = _day(now).difference(DateTime(2024)).inDays;
    return old[dayNumber % old.length];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final note = pick(store, now ?? DateTime.now());
    if (note == null) {
      return const EmptyHint(
        icon: CupertinoIcons.sparkles,
        message: 'Notes you haven\'t opened in a month will resurface here.',
      );
    }
    final preview = note.preview;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
      child: Pressable(
        onTap: () => openNote(context, note),
        semanticLabel: 'Rediscover ${note.displayTitle}, last edited ${Fmt.longDate(note.updatedAt)}',
        child: AppCard(
          color: Color.alphaBlend(c.sand.withValues(alpha: 0.12), c.card),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ItemGlyph(emoji: note.emoji, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'FROM ${Fmt.longDate(note.updatedAt).toUpperCase()}',
                      style: AppType.overline.copyWith(color: c.inkTertiary, fontSize: 10),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      note.displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.headline.copyWith(color: c.ink),
                    ),
                    if (preview.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        preview,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.subhead.copyWith(color: c.inkSecondary),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
