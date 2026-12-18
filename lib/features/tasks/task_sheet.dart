import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../navigation.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// Creates a new task, or edits [task] when provided.
class TaskSheet extends StatefulWidget {
  const TaskSheet({super.key, this.task, this.collectionId, this.initialDue});

  final TaskItem? task;
  final String? collectionId;
  final DateTime? initialDue;

  @override
  State<TaskSheet> createState() => _TaskSheetState();
}

class _TaskSheetState extends State<TaskSheet> {
  late final _title = TextEditingController(text: widget.task?.title);
  late final _notes = TextEditingController(text: widget.task?.notes);
  late DateTime? _due = widget.task?.due ?? widget.initialDue;
  late DateTime? _reminder = widget.task?.reminder;
  late TaskPriority _priority = widget.task?.priority ?? TaskPriority.none;
  late String? _collectionId = widget.task?.collectionId ?? widget.collectionId;

  bool get _editing => widget.task != null;

  @override
  void initState() {
    super.initState();
    _title.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  static DateTime _today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    final store = context.read<WorkspaceStore>();
    if (_editing) {
      final t = widget.task!
        ..title = title
        ..notes = _notes.text
        ..due = _due
        ..reminder = _reminder
        ..priority = _priority
        ..collectionId = _collectionId;
      store.updateTask(t);
    } else {
      store.createTask(
        title: title,
        notes: _notes.text,
        due: _due,
        reminder: _reminder,
        priority: _priority,
        collectionId: _collectionId,
      );
    }
    Haptics.medium();
    Navigator.pop(context);
  }

  Future<DateTime?> _pickDateTime({required DateTime initial, required CupertinoDatePickerMode mode}) async {
    var value = initial;
    final c = context.colors;
    final ok = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (ctx) => Container(
        height: 320,
        padding: const EdgeInsets.only(top: 6),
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

  DateTime _roundedNow(Duration offset) {
    final t = DateTime.now().add(offset);
    return DateTime(t.year, t.month, t.day, t.hour, (t.minute ~/ 5) * 5);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final col = store.collection(_collectionId);
    final today = _today();
    final tomorrow = today.add(const Duration(days: 1));

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(_editing ? 'Edit task' : 'New task', style: AppType.title3.copyWith(color: c.ink)),
                ),
                if (_editing)
                  Semantics(
                    label: 'Delete task',
                    button: true,
                    excludeSemantics: true,
                    child: CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(44, 44),
                      onPressed: () async {
                        if (await confirmDestructive(context, title: 'Delete this task?', action: 'Delete task')) {
                          store.deleteTask(widget.task!);
                          if (context.mounted) Navigator.pop(context);
                        }
                      },
                      child: Icon(CupertinoIcons.trash, color: Theme.of(context).colorScheme.error, size: 20),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            AppCard(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                children: [
                  TextField(
                    controller: _title,
                    autofocus: !_editing,
                    textCapitalization: TextCapitalization.sentences,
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
            const SizedBox(height: 20),
            _Label('Due'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _Choice(label: 'None', selected: _due == null, onTap: () => setState(() => _due = null)),
                _Choice(label: 'Today', selected: _due == today, onTap: () => setState(() => _due = today)),
                _Choice(label: 'Tomorrow', selected: _due == tomorrow, onTap: () => setState(() => _due = tomorrow)),
                _Choice(
                  label: _due != null && _due != today && _due != tomorrow ? Fmt.relativeDay(_due!) : 'Pick date…',
                  icon: CupertinoIcons.calendar,
                  selected: _due != null && _due != today && _due != tomorrow,
                  onTap: () async {
                    final d = await _pickDateTime(initial: _due ?? tomorrow, mode: CupertinoDatePickerMode.date);
                    if (d != null) setState(() => _due = DateTime(d.year, d.month, d.day));
                  },
                ),
              ],
            ),
            const SizedBox(height: 20),
            _Label('Reminder'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _Choice(label: 'None', selected: _reminder == null, onTap: () => setState(() => _reminder = null)),
                _Choice(
                  label: _reminder == null ? 'Set reminder…' : Fmt.dayAndTime(_reminder!),
                  icon: CupertinoIcons.bell,
                  selected: _reminder != null,
                  onTap: () async {
                    final initial =
                        _reminder ??
                        (_due != null
                            ? DateTime(_due!.year, _due!.month, _due!.day, 9)
                            : _roundedNow(const Duration(hours: 1)));
                    final d = await _pickDateTime(initial: initial, mode: CupertinoDatePickerMode.dateAndTime);
                    if (d != null) setState(() => _reminder = d);
                  },
                ),
              ],
            ),
            const SizedBox(height: 20),
            _Label('Priority'),
            SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<TaskPriority>(
                groupValue: _priority,
                backgroundColor: c.fill,
                thumbColor: c.card,
                onValueChanged: (p) {
                  Haptics.selection();
                  setState(() => _priority = p ?? TaskPriority.none);
                },
                children: {
                  for (final p in TaskPriority.values)
                    p: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        p == TaskPriority.none ? 'None' : '${p.name[0].toUpperCase()}${p.name.substring(1)}',
                        style: AppType.subhead.copyWith(color: c.ink),
                      ),
                    ),
                },
              ),
            ),
            const SizedBox(height: 20),
            _Label('Collection'),
            _Choice(
              label: col == null ? 'No collection' : '${col.emoji}  ${col.name}',
              icon: col == null ? CupertinoIcons.folder : null,
              selected: col != null,
              onTap: () async {
                final r = await pickCollection(context, current: _collectionId);
                if (r != null) setState(() => _collectionId = r.id);
              },
            ),
            const SizedBox(height: 28),
            PrimaryButton(label: _editing ? 'Save' : 'Add task', onPressed: _title.text.trim().isEmpty ? null : _save),
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 2, bottom: 8),
    child: Text(text.toUpperCase(), style: AppType.overline.copyWith(color: context.colors.inkTertiary)),
  );
}

class _Choice extends StatelessWidget {
  const _Choice({required this.label, required this.selected, required this.onTap, this.icon});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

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
                Icon(icon, size: 15, color: selected ? c.accent : c.inkSecondary),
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
