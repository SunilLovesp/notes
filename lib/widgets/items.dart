import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../editor/rich_text.dart';
import '../core/haptics.dart';
import '../features/notes/note_actions.dart';
import '../features/tags/tag_widgets.dart';
import '../models/models.dart';
import '../navigation.dart';
import '../state/workspace_store.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Colour for a task priority (shared by rows, the editor and filters).
Color priorityColor(BuildContext context, TaskPriority p) {
  final c = context.colors;
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (p) {
    TaskPriority.urgent => dark ? const Color(0xFFE07A6A) : const Color(0xFFC0392B),
    TaskPriority.high => dark ? const Color(0xFFE0A066) : const Color(0xFFC77A2E),
    TaskPriority.medium => dark ? const Color(0xFFD4B45A) : const Color(0xFFA8831F),
    TaskPriority.low => c.blue,
    TaskPriority.none => c.inkTertiary,
  };
}

/// Emoji glyph shown in a soft rounded square; falls back to a document icon.
class ItemGlyph extends StatelessWidget {
  const ItemGlyph({super.key, this.emoji, this.icon = CupertinoIcons.doc_text, this.size = 36, this.tint});

  final String? emoji;
  final IconData icon;
  final double size;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: tint?.withValues(alpha: 0.14) ?? c.fill,
          borderRadius: BorderRadius.circular(size * 0.28),
        ),
        child: emoji != null
            ? Text(
                emoji!,
                style: TextStyle(fontSize: size * 0.5),
                textScaler: TextScaler.noScaling,
              )
            : Icon(icon, size: size * 0.5, color: tint ?? c.inkSecondary),
      ),
    );
  }
}

/// A note in a vertical list.
class NoteRow extends StatelessWidget {
  const NoteRow({
    super.key,
    required this.note,
    this.showCollection = true,
    this.selected,
    this.onTap,
    this.onLongPress,
    this.meta,
    this.longPress = true,
  });

  final Note note;
  final bool showCollection;

  /// False when a parent (e.g. a drag-and-drop wrapper) handles long presses.
  final bool longPress;

  /// Non-null while the list is in multi-select mode.
  final bool? selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Replaces the "edited …" timestamp (e.g. "12 days left" in Recently Deleted).
  final String? meta;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.read<WorkspaceStore>();
    final col = showCollection ? store.collection(note.collectionId) : null;
    final preview = note.locked ? '' : note.preview;
    final selecting = selected != null;
    return Pressable(
      onTap: onTap ?? () => openNote(context, note),
      onLongPress: longPress ? (onLongPress ?? () => showNoteActions(context, note)) : null,
      scale: 0.985,
      haptic: !selecting,
      semanticLabel: [
        if (selecting) selected! ? 'Selected' : 'Not selected',
        note.displayTitle,
        if (note.pinned) 'pinned',
        if (note.favorite) 'favorite',
        if (preview.isNotEmpty) preview,
        meta ?? 'edited ${Fmt.ago(note.updatedAt)}',
      ].join(', '),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        color: selected == true ? c.accentSoft : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.page, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: selecting
                  ? Padding(
                      padding: const EdgeInsets.only(right: 12, top: 7),
                      child: SelectionCheck(selected: selected!),
                    )
                  : const SizedBox.shrink(),
            ),
            ItemGlyph(emoji: note.emoji),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          note.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.headline.copyWith(color: c.ink),
                        ),
                      ),
                      if (note.locked) ...[
                        Icon(CupertinoIcons.lock_fill, size: 13, color: c.inkTertiary),
                        const SizedBox(width: 4),
                      ],
                      if (note.pinned) Icon(CupertinoIcons.pin_fill, size: 13, color: c.inkTertiary),
                      if (note.favorite) ...[
                        const SizedBox(width: 4),
                        Icon(CupertinoIcons.star_fill, size: 13, color: c.sand),
                      ],
                    ],
                  ),
                  if (preview.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      preview,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.subhead.copyWith(color: c.inkSecondary),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(meta ?? Fmt.ago(note.updatedAt), style: AppType.caption.copyWith(color: c.inkTertiary)),
                      if (col != null) MetaChip(label: '${col.emoji} ${col.name}'),
                      for (final t in store.tagsOf(note).take(2)) TagChip(tag: t, small: true),
                      if (note.reminder != null) const MetaChip(label: '', icon: CupertinoIcons.bell),
                    ],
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

/// Round check used in multi-select mode.
class SelectionCheck extends StatelessWidget {
  const SelectionCheck({super.key, required this.selected});
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutBack,
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: selected ? c.accent : c.card,
          border: Border.all(color: selected ? c.accent : c.inkTertiary, width: 1.5),
        ),
        child: selected
            ? Icon(CupertinoIcons.checkmark, size: 13, color: Theme.of(context).colorScheme.onPrimary)
            : null,
      ),
    );
  }
}

/// A note in the grid layout of the Notes tab.
class NoteGridCard extends StatelessWidget {
  const NoteGridCard({super.key, required this.note, this.selected, this.onTap, this.onLongPress});

  final Note note;
  final bool? selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.read<WorkspaceStore>();
    final col = store.collection(note.collectionId);
    final preview = note.body.trim();
    final selecting = selected != null;
    return Pressable(
      onTap: onTap ?? () => openNote(context, note),
      onLongPress: onLongPress ?? () => showNoteActions(context, note),
      haptic: !selecting,
      semanticLabel: [
        if (selecting) selected! ? 'Selected' : 'Not selected',
        note.displayTitle,
        if (note.pinned) 'pinned',
        if (note.favorite) 'favorite',
        if (note.preview.isNotEmpty) note.preview,
        'edited ${Fmt.ago(note.updatedAt)}',
      ].join(', '),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected == true ? Color.alphaBlend(c.accentSoft, c.card) : c.card,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: selected == true ? c.accent : c.cardBorder, width: selected == true ? 1.5 : 0.75),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ItemGlyph(emoji: note.emoji, size: 30),
                const Spacer(),
                if (selecting)
                  SelectionCheck(selected: selected!)
                else ...[
                  if (note.pinned) Icon(CupertinoIcons.pin_fill, size: 13, color: c.inkTertiary),
                  if (note.favorite) ...[
                    const SizedBox(width: 4),
                    Icon(CupertinoIcons.star_fill, size: 13, color: c.sand),
                  ],
                ],
              ],
            ),
            const SizedBox(height: 10),
            Text(
              note.displayTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppType.headline.copyWith(color: c.ink, fontSize: 16),
            ),
            const SizedBox(height: 4),
            Expanded(
              // Show only whole lines so the preview never ends in a half-cut row.
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final style = AppType.footnote.copyWith(color: c.inkSecondary, height: 1.35);
                  final lineHeight = MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
                  final lines = (constraints.maxHeight / lineHeight).floor();
                  if (lines < 1) return const SizedBox.shrink();
                  return Text(
                    preview.replaceAll(RegExp(r'^#+\s*', multiLine: true), ''),
                    maxLines: lines,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Flexible(
                  child: Text(
                    Fmt.ago(note.updatedAt),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.caption.copyWith(color: c.inkTertiary),
                  ),
                ),
                if (col != null) ...[
                  const SizedBox(width: 6),
                  Flexible(child: MetaChip(label: '${col.emoji} ${col.name}')),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A compact note card for horizontal carousels on the dashboard.
class NoteCard extends StatelessWidget {
  const NoteCard({super.key, required this.note, this.width = 168});

  final Note note;
  final double width;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final preview = note.locked ? '' : note.preview;
    return Pressable(
      onTap: () => openNote(context, note),
      onLongPress: () => showNoteActions(context, note),
      semanticLabel: '${note.displayTitle}${preview.isEmpty ? '' : ', $preview'}',
      child: SizedBox(
        width: width,
        child: AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ItemGlyph(emoji: note.emoji, size: 30),
                  const Spacer(),
                  if (note.pinned) Icon(CupertinoIcons.pin_fill, size: 13, color: c.inkTertiary),
                  if (note.favorite) ...[
                    const SizedBox(width: 4),
                    Icon(CupertinoIcons.star_fill, size: 13, color: c.sand),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              Text(
                note.displayTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppType.headline.copyWith(color: c.ink, fontSize: 16),
              ),
              const SizedBox(height: 4),
              Expanded(
                child: Text(
                  preview,
                  maxLines: 3,
                  overflow: TextOverflow.fade,
                  style: AppType.footnote.copyWith(color: c.inkSecondary),
                ),
              ),
              Text(Fmt.ago(note.updatedAt), style: AppType.caption.copyWith(color: c.inkTertiary)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Circular checkbox with a springy fill animation.
class TaskCheckbox extends StatelessWidget {
  const TaskCheckbox({super.key, required this.done, required this.onChanged, this.priority = TaskPriority.none});

  final bool done;
  final VoidCallback onChanged;
  final TaskPriority priority;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ring = priority == TaskPriority.none ? c.inkTertiary : priorityColor(context, priority);
    return Semantics(
      checked: done,
      button: true,
      label: done ? 'Mark as not done' : 'Mark as done',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          done ? Haptics.selection() : Haptics.medium();
          onChanged();
        },
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutBack,
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: done ? c.accent : Colors.transparent,
                border: Border.all(color: done ? c.accent : ring, width: 1.6),
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
                child: done
                    ? Icon(
                        CupertinoIcons.checkmark,
                        key: const ValueKey(1),
                        size: 13,
                        color: Theme.of(context).colorScheme.onPrimary,
                      )
                    : const SizedBox(key: ValueKey(0)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class TaskRow extends StatelessWidget {
  const TaskRow({
    super.key,
    required this.task,
    this.showReminder = false,
    this.dense = false,
    this.showCollection = true,
  });

  final TaskItem task;
  final bool showReminder;
  final bool dense;
  final bool showCollection;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.read<WorkspaceStore>();
    final col = showCollection ? store.collection(task.collectionId) : null;
    final cat = store.category(task.categoryId);
    final linked = store.linkedNotes(task);
    final now = DateTime.now();
    final overdue =
        !task.done &&
        task.due != null &&
        DateTime(task.due!.year, task.due!.month, task.due!.day).isBefore(DateTime(now.year, now.month, now.day));

    final meta = <Widget>[
      if (showReminder && task.reminder != null)
        MetaChip(label: Fmt.dayAndTime(task.reminder!), icon: CupertinoIcons.bell, color: c.blue)
      else if (task.due != null)
        MetaChip(
          label: overdue ? 'Overdue · ${Fmt.relativeDay(task.due!)}' : Fmt.relativeDay(task.due!),
          icon: CupertinoIcons.calendar,
          color: overdue ? Theme.of(context).colorScheme.error : null,
        ),
      if (!showReminder && task.reminder != null && !task.done)
        MetaChip(label: Fmt.time(task.reminder!), icon: CupertinoIcons.bell, color: c.blue),
      if (task.priority.index >= TaskPriority.high.index)
        MetaChip(
          label: task.priority.label,
          icon: CupertinoIcons.flag_fill,
          color: priorityColor(context, task.priority),
        ),
      if (task.repeat != RepeatRule.none) const MetaChip(label: '', icon: CupertinoIcons.repeat),
      if (task.subtasks.isNotEmpty)
        MetaChip(label: '${task.subtasksDone}/${task.subtasks.length}', icon: CupertinoIcons.checkmark_square),
      if (cat != null)
        MetaChip(
          label: '${cat.emoji} ${cat.name}',
          color: TextPalette.colors[cat.colorIndex % 9].text(Theme.of(context).brightness),
        ),
      if (linked.isNotEmpty)
        MetaChip(
          label: linked.length == 1 ? linked.first.displayTitle : '${linked.length} notes',
          icon: CupertinoIcons.doc_text,
        ),
      if (col != null) MetaChip(label: '${col.emoji} ${col.name}'),
    ];

    return Semantics(
      container: true,
      child: Padding(
        padding: EdgeInsets.only(
          left: AppSpace.page - 12,
          right: AppSpace.page,
          top: dense ? 0 : 2,
          bottom: dense ? 0 : 2,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TaskCheckbox(
              done: task.done,
              priority: task.priority,
              onChanged: () {
                final next = store.toggleTask(task);
                if (next != null) showAppSnackBar(context, 'Done. Next: ${Fmt.relativeDay(next)}');
              },
            ),
            Expanded(
              child: Pressable(
                scale: 0.99,
                onTap: () => openTask(context, task),
                semanticLabel: [
                  task.title,
                  if (task.done) 'completed',
                  if (task.priority != TaskPriority.none) '${task.priority.label} priority',
                  if (task.subtasks.isNotEmpty) '${task.subtasksDone} of ${task.subtasks.length} subtasks done',
                  if (cat != null) cat.name,
                  if (task.due != null) '${overdue ? 'overdue, ' : ''}due ${Fmt.relativeDay(task.due!)}',
                  if (task.reminder != null) 'reminder ${Fmt.dayAndTime(task.reminder!)}',
                ].join(', '),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 200),
                        style: AppType.body.copyWith(
                          height: 1.25,
                          color: task.done ? c.inkTertiary : c.ink,
                          decoration: task.done ? TextDecoration.lineThrough : null,
                          decorationColor: c.inkTertiary,
                        ),
                        child: Text(task.title),
                      ),
                      if (meta.isNotEmpty && !task.done) ...[
                        const SizedBox(height: 6),
                        Wrap(spacing: 6, runSpacing: 4, children: meta),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CollectionTile extends StatelessWidget {
  const CollectionTile({super.key, required this.collection, this.width});

  final Collection collection;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final count = store.itemCount(collection.id);
    final subs = store.childrenOf(collection.id).length;
    final tint = collectionColor(context, collection.colorIndex);
    final detail = [
      '$count ${count == 1 ? 'item' : 'items'}',
      if (subs > 0) '$subs ${subs == 1 ? 'folder' : 'folders'}',
    ].join(' · ');
    return Pressable(
      onTap: () => openCollection(context, collection),
      semanticLabel: '${collection.name}, $detail',
      child: SizedBox(
        width: width,
        child: AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  ItemGlyph(emoji: collection.emoji, size: 34, tint: tint),
                  const Spacer(),
                  if (collection.favorite) Icon(CupertinoIcons.star_fill, size: 13, color: c.sand),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                collection.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.headline.copyWith(color: c.ink),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.footnote.copyWith(color: c.inkSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
