import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/haptics.dart';
import '../../editor/rich_text.dart';
import '../../models/models.dart';
import '../../navigation.dart';
import '../../state/settings_store.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/items.dart';
import '../notes/note_actions.dart';
import 'task_categories.dart';

/// Creates a new task, or edits [task]. Edits are made on a copy and applied on Save, and
/// closing with unsaved changes asks first, so nothing is lost or half-applied.
class TaskSheet extends StatefulWidget {
  const TaskSheet({super.key, this.task, this.collectionId, this.initialDue, this.linkNoteId, this.initialPriority});

  final TaskItem? task;
  final String? collectionId;
  final DateTime? initialDue;

  /// Links a new task to this note (when created from a note).
  final String? linkNoteId;
  final TaskPriority? initialPriority;

  @override
  State<TaskSheet> createState() => _TaskSheetState();
}

class _TaskSheetState extends State<TaskSheet> {
  late final TaskItem _draft;
  late final String _initial;
  late final _title = TextEditingController(text: _draft.title);
  late final _notes = TextEditingController(text: _draft.notes);
  final _newSubtask = TextEditingController();
  final _newSubtaskFocus = FocusNode();
  final _subtaskControllers = <String, TextEditingController>{};
  bool _notificationsDenied = false;

  bool get _editing => widget.task != null;

  @override
  void initState() {
    super.initState();
    _draft =
        widget.task?.copy() ??
        TaskItem(
          id: '',
          title: '',
          due: widget.initialDue,
          priority: widget.initialPriority ?? TaskPriority.none,
          collectionId: widget.collectionId,
          noteIds: [if (widget.linkNoteId != null) widget.linkNoteId!],
          createdAt: DateTime.now(),
        );
    _initial = jsonEncode(_draft.toJson());
    _title.addListener(() => setState(() => _draft.title = _title.text));
    _notes.addListener(() => _draft.notes = _notes.text);
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    _newSubtask.dispose();
    _newSubtaskFocus.dispose();
    for (final c in _subtaskControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _dirty => _editing ? jsonEncode(_draft.toJson()) != _initial : _draft.title.trim().isNotEmpty;

  static DateTime _today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    _draft
      ..title = title
      ..subtasks.removeWhere((s) => s.title.trim().isEmpty);
    final store = context.read<WorkspaceStore>();
    if (_editing) {
      widget.task!.assignFrom(_draft);
      store.updateTask(widget.task!);
    } else {
      store.createTask(
        title: title,
        notes: _draft.notes,
        due: _draft.due,
        reminder: _draft.reminder,
        priority: _draft.priority,
        collectionId: _draft.collectionId,
        categoryId: _draft.categoryId,
        subtasks: _draft.subtasks,
        noteIds: _draft.noteIds,
        repeat: _draft.repeat,
      );
    }
    Haptics.medium();
    _closing = true;
    Navigator.pop(context);
  }

  /// Set once saved or discarded so the pop isn't intercepted.
  bool _closing = false;

  Future<void> _confirmClose() async {
    final choice = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('You have unsaved changes'),
        actions: [
          if (_title.text.trim().isNotEmpty)
            CupertinoActionSheetAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(ctx, 'save'),
              child: Text(_editing ? 'Save Changes' : 'Add Task'),
            ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, 'discard'),
            child: const Text('Discard'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Keep Editing'),
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'save') _save();
    if (choice == 'discard') {
      _closing = true;
      setState(() {});
      Navigator.pop(context);
    }
  }

  Future<DateTime?> _pickDateTime({required DateTime initial, required CupertinoDatePickerMode mode}) async {
    var value = initial;
    final c = context.colors;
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
                  mode: mode,
                  initialDateTime: initial,
                  minuteInterval: 5,
                  onDateTimeChanged: (d) {
                    Haptics.selection();
                    value = d;
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return ok == true ? value : null;
  }

  Future<void> _setReminder(DateTime? when) async {
    setState(() => _draft.reminder = when);
    if (when == null) return;
    final granted = await context.read<WorkspaceStore>().reminders.requestPermission();
    if (mounted) setState(() => _notificationsDenied = !granted);
  }

  DateTime _rounded(DateTime t) {
    final m = ((t.minute + 4) ~/ 5) * 5;
    return DateTime(t.year, t.month, t.day, t.hour).add(Duration(minutes: m));
  }

  void _addSubtask() {
    final text = _newSubtask.text.trim();
    if (text.isEmpty) return;
    Haptics.selection();
    setState(() => _draft.subtasks.add(Subtask(title: text)));
    _newSubtask.clear();
    _newSubtaskFocus.requestFocus();
  }

  Future<void> _linkNote() async {
    final note = await pickNote(context, excluding: _draft.noteIds.toSet());
    if (note != null) setState(() => _draft.noteIds.add(note.id));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final settings = context.watch<SettingsStore>();
    final col = store.collection(_draft.collectionId);
    final today = _today();
    final tomorrow = today.add(const Duration(days: 1));
    final nextWeek = today.add(Duration(days: 8 - today.weekday)); // next Monday
    final customDue = _draft.due != null && _draft.due != today && _draft.due != tomorrow && _draft.due != nextWeek;
    final linked = _draft.noteIds.map(store.note).whereType<Note>().where((n) => !n.isTrashed).toList();

    return PopScope(
      canPop: _closing || !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmClose();
      },
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
            child: Row(
              children: [
                CupertinoButton(
                  onPressed: () => Navigator.maybePop(context),
                  child: Text('Cancel', style: AppType.body.copyWith(color: c.inkSecondary)),
                ),
                Expanded(
                  child: Text(
                    _editing ? 'Edit task' : 'New task',
                    textAlign: TextAlign.center,
                    style: AppType.headline.copyWith(color: c.ink),
                  ),
                ),
                CupertinoButton(
                  onPressed: _title.text.trim().isEmpty ? null : _save,
                  child: Text(
                    _editing ? 'Save' : 'Add',
                    style: AppType.body.copyWith(
                      color: _title.text.trim().isEmpty ? c.inkTertiary : c.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              key: const Key('task-sheet-list'),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(AppSpace.page, 4, AppSpace.page, 40),
              children: [
                AppCard(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(
                    children: [
                      TextField(
                        controller: _title,
                        autofocus: !_editing,
                        maxLines: null,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.done,
                        style: AppType.headline.copyWith(color: c.ink, fontSize: 18),
                        decoration: const InputDecoration(hintText: 'What needs to be done?', isCollapsed: true),
                        onSubmitted: (_) => _save(),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _notes,
                        maxLines: null,
                        style: AppType.subhead.copyWith(color: c.inkSecondary),
                        decoration: InputDecoration(
                          hintText: 'Notes',
                          hintStyle: AppType.subhead.copyWith(color: c.inkTertiary),
                          isCollapsed: true,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_editing) ...[
                  const SizedBox(height: 12),
                  _CompleteButton(
                    done: _draft.done,
                    onTap: () {
                      final t = widget.task!;
                      if (_title.text.trim().isNotEmpty) _draft.title = _title.text.trim();
                      t.assignFrom(_draft);
                      final next = store.toggleTask(t);
                      _closing = true;
                      final nav = Navigator.of(context)..pop();
                      if (next != null) showAppSnackBar(nav.context, 'Done. Next: ${Fmt.relativeDay(next)}');
                    },
                  ),
                ],
                _Label(
                  'Subtasks${_draft.subtasks.isEmpty ? '' : ' · ${_draft.subtasksDone}/${_draft.subtasks.length}'}',
                ),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      if (_draft.subtasks.isNotEmpty)
                        ReorderableListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          buildDefaultDragHandles: false,
                          itemCount: _draft.subtasks.length,
                          onReorderItem: (a, b) {
                            Haptics.selection();
                            setState(() => _draft.subtasks.insert(b, _draft.subtasks.removeAt(a)));
                          },
                          itemBuilder: (context, i) {
                            final s = _draft.subtasks[i];
                            final ctl = _subtaskControllers.putIfAbsent(
                              s.id,
                              () => TextEditingController(text: s.title),
                            );
                            return Row(
                              key: ValueKey(s.id),
                              children: [
                                SizedBox(
                                  width: 44,
                                  child: TaskCheckbox(done: s.done, onChanged: () => setState(() => s.done = !s.done)),
                                ),
                                Expanded(
                                  child: TextField(
                                    controller: ctl,
                                    style: AppType.body.copyWith(
                                      color: s.done ? c.inkTertiary : c.ink,
                                      decoration: s.done ? TextDecoration.lineThrough : null,
                                      decorationColor: c.inkTertiary,
                                    ),
                                    decoration: const InputDecoration(isCollapsed: true, hintText: 'Subtask'),
                                    onChanged: (v) => setState(() => s.title = v),
                                  ),
                                ),
                                Semantics(
                                  label: 'Remove subtask ${s.title}',
                                  button: true,
                                  excludeSemantics: true,
                                  child: CupertinoButton(
                                    padding: EdgeInsets.zero,
                                    minimumSize: const Size(36, 44),
                                    onPressed: () => setState(() => _draft.subtasks.remove(s)),
                                    child: Icon(CupertinoIcons.xmark_circle_fill, size: 18, color: c.inkTertiary),
                                  ),
                                ),
                                ReorderableDragStartListener(
                                  index: i,
                                  child: Semantics(
                                    label: 'Reorder ${s.title}',
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(4, 10, 12, 10),
                                      child: Icon(Icons.drag_indicator, size: 18, color: c.inkTertiary),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      Row(
                        children: [
                          SizedBox(width: 44, height: 44, child: Icon(CupertinoIcons.plus, size: 18, color: c.accent)),
                          Expanded(
                            child: TextField(
                              controller: _newSubtask,
                              focusNode: _newSubtaskFocus,
                              textCapitalization: TextCapitalization.sentences,
                              textInputAction: TextInputAction.next,
                              style: AppType.body.copyWith(color: c.ink),
                              decoration: InputDecoration(
                                isCollapsed: true,
                                hintText: 'Add subtask',
                                hintStyle: AppType.body.copyWith(color: c.inkTertiary),
                              ),
                              onSubmitted: (_) => _addSubtask(),
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                      ),
                    ],
                  ),
                ),
                const _Label('Due'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Choice(
                      label: 'None',
                      selected: _draft.due == null,
                      onTap: () => setState(() => _draft.due = null),
                    ),
                    _Choice(
                      label: 'Today',
                      selected: _draft.due == today,
                      onTap: () => setState(() => _draft.due = today),
                    ),
                    _Choice(
                      label: 'Tomorrow',
                      selected: _draft.due == tomorrow,
                      onTap: () => setState(() => _draft.due = tomorrow),
                    ),
                    _Choice(
                      label: 'Next week',
                      selected: _draft.due == nextWeek,
                      onTap: () => setState(() => _draft.due = nextWeek),
                    ),
                    _Choice(
                      label: customDue ? Fmt.relativeDay(_draft.due!) : 'Pick date…',
                      icon: CupertinoIcons.calendar,
                      selected: customDue,
                      onTap: () async {
                        final d = await _pickDateTime(
                          initial: _draft.due ?? tomorrow,
                          mode: CupertinoDatePickerMode.date,
                        );
                        if (d != null) setState(() => _draft.due = DateTime(d.year, d.month, d.day));
                      },
                    ),
                  ],
                ),
                const _Label('Reminder'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Choice(label: 'None', selected: _draft.reminder == null, onTap: () => _setReminder(null)),
                    if (_draft.reminder == null) ...[
                      _Choice(
                        label: 'In 1 hour',
                        icon: CupertinoIcons.bell,
                        selected: false,
                        onTap: () => _setReminder(_rounded(DateTime.now().add(const Duration(hours: 1)))),
                      ),
                      _Choice(
                        label:
                            '${_draft.due != null ? 'Due date' : 'Tomorrow'}, ${Fmt.time(settings.reminderOn(_draft.due ?? tomorrow))}',
                        icon: CupertinoIcons.bell,
                        selected: false,
                        onTap: () => _setReminder(settings.reminderOn(_draft.due ?? tomorrow)),
                      ),
                    ],
                    _Choice(
                      label: _draft.reminder == null ? 'Pick time…' : Fmt.dayAndTime(_draft.reminder!),
                      icon: CupertinoIcons.bell,
                      selected: _draft.reminder != null,
                      onTap: () async {
                        final d = await _pickDateTime(
                          initial: _draft.reminder ?? _rounded(DateTime.now().add(const Duration(hours: 1))),
                          mode: CupertinoDatePickerMode.dateAndTime,
                        );
                        if (d != null) _setReminder(d);
                      },
                    ),
                  ],
                ),
                if (_draft.reminder != null && !_draft.reminder!.isAfter(DateTime.now()))
                  _Hint(
                    icon: CupertinoIcons.clock,
                    text: 'This time has passed, so no notification will be sent.',
                    color: c.inkSecondary,
                  ),
                if (_notificationsDenied)
                  _Hint(
                    icon: CupertinoIcons.bell_slash,
                    text: 'Notifications are off for this app. Turn them on in Settings to get reminders.',
                    color: Theme.of(context).colorScheme.error,
                  ),
                if (_draft.due != null || _draft.reminder != null) ...[
                  const _Label('Repeat'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final r in RepeatRule.values)
                        _Choice(
                          label: r.label,
                          icon: r == RepeatRule.none ? null : CupertinoIcons.repeat,
                          selected: _draft.repeat == r,
                          onTap: () => setState(() => _draft.repeat = r),
                        ),
                    ],
                  ),
                  if (_draft.repeat != RepeatRule.none)
                    _Hint(
                      icon: CupertinoIcons.info,
                      text: 'Completing this task moves it to its next date.',
                      color: c.inkSecondary,
                    ),
                ],
                const _Label('Priority'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final p in TaskPriority.values)
                      _Choice(
                        label: p.label,
                        icon: p == TaskPriority.none ? null : CupertinoIcons.flag_fill,
                        iconColor: p == TaskPriority.none ? null : priorityColor(context, p),
                        selected: _draft.priority == p,
                        onTap: () => setState(() => _draft.priority = p),
                      ),
                  ],
                ),
                Row(
                  children: [
                    const Expanded(child: _Label('Category')),
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(44, 30),
                        onPressed: () => showCategoriesManager(context),
                        child: Text('Edit', style: AppType.footnote.copyWith(color: c.accent)),
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Choice(
                      label: 'None',
                      selected: _draft.categoryId == null,
                      onTap: () => setState(() => _draft.categoryId = null),
                    ),
                    for (final cat in store.categories)
                      _Choice(
                        label: '${cat.emoji} ${cat.name}',
                        selected: _draft.categoryId == cat.id,
                        onTap: () => setState(() => _draft.categoryId = cat.id),
                      ),
                  ],
                ),
                const _Label('Collection'),
                Align(
                  alignment: Alignment.centerLeft,
                  child: _Choice(
                    label: col == null ? 'No collection' : '${col.emoji}  ${store.pathLabel(col.id)}',
                    icon: col == null ? CupertinoIcons.folder : null,
                    selected: col != null,
                    onTap: () async {
                      final r = await pickCollection(context, current: _draft.collectionId);
                      if (r != null) setState(() => _draft.collectionId = r.id);
                    },
                  ),
                ),
                const _Label('Linked notes'),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      for (final n in linked)
                        Row(
                          children: [
                            Expanded(
                              child: Pressable(
                                semanticLabel: 'Open note ${n.displayTitle}',
                                onTap: () => openNote(context, n),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                                  child: Row(
                                    children: [
                                      ItemGlyph(emoji: n.emoji, size: 30),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          n.displayTitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppType.body.copyWith(color: c.ink),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Semantics(
                              label: 'Unlink ${n.displayTitle}',
                              button: true,
                              excludeSemantics: true,
                              child: CupertinoButton(
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(44, 44),
                                onPressed: () => setState(() => _draft.noteIds.remove(n.id)),
                                child: Icon(CupertinoIcons.xmark_circle_fill, size: 18, color: c.inkTertiary),
                              ),
                            ),
                          ],
                        ),
                      Pressable(
                        semanticLabel: 'Link a note',
                        onTap: _linkNote,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                          child: Row(
                            children: [
                              Icon(CupertinoIcons.link, size: 18, color: c.accent),
                              const SizedBox(width: 10),
                              Text('Link a note', style: AppType.body.copyWith(color: c.accent)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_editing) ...[
                  const SizedBox(height: 28),
                  Center(
                    child: CupertinoButton(
                      onPressed: () async {
                        final t = widget.task!;
                        final ok = await confirmDestructive(context, title: 'Delete this task?', action: 'Delete Task');
                        if (!ok || !mounted) return;
                        final nav = Navigator.of(this.context);
                        final undo = store.deleteTask(t);
                        _closing = true;
                        setState(() {});
                        nav.pop();
                        showUndoToast(nav.context, 'Task deleted', undo);
                      },
                      child: Text(
                        'Delete Task',
                        style: AppType.body.copyWith(color: Theme.of(context).colorScheme.error),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CompleteButton extends StatelessWidget {
  const _CompleteButton({required this.done, required this.onTap});
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => done
      ? SecondaryButton(label: 'Mark as not done', icon: CupertinoIcons.arrow_counterclockwise, onPressed: onTap)
      : PrimaryButton(label: 'Mark as complete', icon: CupertinoIcons.checkmark_alt, onPressed: onTap);
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 2, bottom: 8, top: 22),
    child: Semantics(
      header: true,
      child: Text(text.toUpperCase(), style: AppType.overline.copyWith(color: context.colors.inkTertiary)),
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint({required this.icon, required this.text, required this.color});
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, left: 2),
    child: Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: AppType.footnote.copyWith(color: color)),
          ),
        ],
      ),
    ),
  );
}

class _Choice extends StatelessWidget {
  const _Choice({required this.label, required this.selected, required this.onTap, this.icon, this.iconColor});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      selected: selected,
      child: Pressable(
        onTap: () {
          Haptics.selection();
          onTap();
        },
        haptic: false,
        semanticLabel: label,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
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
                Icon(icon, size: 14, color: iconColor ?? (selected ? c.accent : c.inkSecondary)),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  style: AppType.subhead.copyWith(
                    color: selected ? c.accent : c.ink,
                    fontWeight: selected ? FontWeight.w600 : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Picks a note to link (searchable). Returns null if dismissed.
Future<Note?> pickNote(BuildContext context, {Set<String> excluding = const {}}) {
  return showAppSheet<Note>(context, expand: true, builder: (ctx) => _NotePicker(excluding: excluding));
}

class _NotePicker extends StatefulWidget {
  const _NotePicker({required this.excluding});
  final Set<String> excluding;

  @override
  State<_NotePicker> createState() => _NotePickerState();
}

class _NotePickerState extends State<_NotePicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final q = _q.trim().toLowerCase();
    final notes = store.notesByRecent
        .where((n) => !widget.excluding.contains(n.id))
        .where((n) => q.isEmpty || n.title.toLowerCase().contains(q) || n.body.toLowerCase().contains(q))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 8),
          child: Text('Link a note', style: AppType.title2.copyWith(color: c.ink)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 8),
          child: CupertinoSearchTextField(
            placeholder: 'Search notes',
            backgroundColor: c.fill,
            style: AppType.body.copyWith(color: c.ink),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        Expanded(
          child: notes.isEmpty
              ? Center(
                  child: Text('No notes found', style: AppType.subhead.copyWith(color: c.inkSecondary)),
                )
              : ListView(
                  children: [
                    for (final n in notes) NoteRow(note: n, longPress: false, onTap: () => Navigator.pop(context, n)),
                  ],
                ),
        ),
      ],
    );
  }
}

/// A category's label colour.
Color categoryColor(BuildContext context, TaskCategory c) =>
    TextPalette.colors[c.colorIndex % TextPalette.colors.length].text(Theme.of(context).brightness);
