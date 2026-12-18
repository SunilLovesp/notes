import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../navigation.dart';
import '../../state/settings_store.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/items.dart';
import '../../widgets/large_title_page.dart';
import '../notes/note_actions.dart';
import 'task_filters.dart';

class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  late TaskView _view = context.read<SettingsStore>().defaultTaskView;
  TaskFilter _filter = const TaskFilter();
  late TaskSort _sort = context.read<SettingsStore>().defaultTaskSort;
  bool _showCompletedInAll = false;
  final _quickAdd = TextEditingController();
  final _quickAddFocus = FocusNode();

  @override
  void dispose() {
    _quickAdd.dispose();
    _quickAddFocus.dispose();
    super.dispose();
  }

  static DateTime _today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  /// New tasks inherit the current view's date.
  DateTime? get _defaultDue => switch (_view) {
    TaskView.today || TaskView.overdue => _today(),
    TaskView.upcoming => _today().add(const Duration(days: 1)),
    _ => null,
  };

  void _addQuick() {
    final text = _quickAdd.text.trim();
    if (text.isEmpty) return;
    final f = _filter;
    context.read<WorkspaceStore>().createTask(
      title: text,
      due: _defaultDue,
      // Respect active filters so the new task stays visible.
      priority: f.priorities.length == 1 ? f.priorities.first : TaskPriority.none,
      categoryId: f.categoryId,
      collectionId: f.collectionId,
    );
    Haptics.medium();
    _quickAdd.clear();
    _quickAddFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final tasks = store.tasksFor(_view, filter: _filter, sort: _sort);

    return LargeTitlePage(
      title: 'Tasks',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              NavIconButton(
                icon: CupertinoIcons.line_horizontal_3_decrease,
                label: _filter.isActive ? 'Filter and sort, filters on' : 'Filter and sort',
                onPressed: () => showTaskFilters(
                  context,
                  filter: _filter,
                  sort: _sort,
                  onChanged: (f, s) => setState(() {
                    _filter = f;
                    _sort = s;
                  }),
                ),
              ),
              if (_filter.isActive)
                Positioned(
                  right: 2,
                  top: 10,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
                  ),
                ),
            ],
          ),
          NavIconButton(
            icon: CupertinoIcons.plus_circle,
            label: 'New task',
            onPressed: () => createTask(context, due: _defaultDue),
          ),
        ],
      ),
      slivers: [
        SliverToBoxAdapter(child: _viewChips(context, store)),
        if (_filter.isActive) SliverToBoxAdapter(child: _filterChips(context, store)),
        if (_view != TaskView.completed) SliverToBoxAdapter(child: _quickAddRow(context)),
        if (_view == TaskView.today && store.countFor(TaskView.overdue) > 0)
          SliverToBoxAdapter(child: _overdueBanner(context, store.countFor(TaskView.overdue))),
        if (_view == TaskView.overdue && tasks.isNotEmpty)
          SliverToBoxAdapter(child: _rescheduleAll(context, store, tasks)),
        if (_view == TaskView.completed && tasks.isNotEmpty) SliverToBoxAdapter(child: _clearCompleted(context, store)),
        if (tasks.isEmpty) SliverToBoxAdapter(child: _empty(context, store)) else ..._list(context, store, tasks),
      ],
    );
  }

  // ---------- Header pieces ----------

  Widget _viewChips(BuildContext context, WorkspaceStore store) {
    final c = context.colors;
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 10, AppSpace.page, 4),
        children: [
          for (final v in TaskView.values) ...[
            Builder(
              builder: (context) {
                final selected = v == _view;
                final count = v == TaskView.completed ? 0 : store.countFor(v);
                final alert = v == TaskView.overdue && count > 0;
                return Semantics(
                  selected: selected,
                  button: true,
                  label: '${v.label}${count > 0 ? ', $count' : ''}',
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () {
                      Haptics.selection();
                      setState(() => _view = v);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected ? c.ink : c.card,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: selected ? c.ink : c.cardBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            v.label,
                            style: AppType.subhead.copyWith(
                              color: selected ? c.background : c.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (count > 0) ...[
                            const SizedBox(width: 6),
                            Text(
                              '$count',
                              style: AppType.footnote.copyWith(
                                color: alert
                                    ? Theme.of(context).colorScheme.error
                                    : (selected ? c.background.withValues(alpha: 0.7) : c.inkTertiary),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _filterChips(BuildContext context, WorkspaceStore store) {
    final c = context.colors;
    final chips = <(String, TaskFilter)>[
      for (final p in _filter.priorities)
        ('${p.label} priority', _filter.copyWith(priorities: {..._filter.priorities}..remove(p))),
      if (_filter.categoryId != null)
        (store.category(_filter.categoryId)?.name ?? 'Category', _filter.copyWith(categoryId: () => null)),
      if (_filter.collectionId != null)
        (store.collection(_filter.collectionId)?.name ?? 'Collection', _filter.copyWith(collectionId: () => null)),
      if (_filter.linkedToNotes) ('Linked to notes', _filter.copyWith(linkedToNotes: false)),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 6, AppSpace.page, 0),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (label, next) in chips)
            Pressable(
              semanticLabel: 'Filter $label. Remove',
              onTap: () => setState(() => _filter = next),
              child: Container(
                padding: const EdgeInsets.fromLTRB(9, 4, 7, 4),
                decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(7)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: AppType.caption.copyWith(color: c.accent, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 4),
                    Icon(CupertinoIcons.xmark, size: 10, color: c.accent),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _quickAddRow(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 12, AppSpace.page, 4),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
        child: Row(
          children: [
            Icon(CupertinoIcons.plus, size: 18, color: c.accent),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _quickAdd,
                focusNode: _quickAddFocus,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                style: AppType.body.copyWith(color: c.ink),
                decoration: InputDecoration(
                  hintText: switch (_view) {
                    TaskView.today || TaskView.overdue => 'Add a task for today',
                    TaskView.upcoming => 'Add a task for tomorrow',
                    _ => 'Add a task',
                  },
                ),
                onSubmitted: (_) => _addQuick(),
              ),
            ),
            Semantics(
              label: 'More options for new task',
              button: true,
              excludeSemantics: true,
              child: CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 44),
                onPressed: () => createTask(context, due: _defaultDue),
                child: Icon(CupertinoIcons.slider_horizontal_3, size: 18, color: c.inkSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _overdueBanner(BuildContext context, int count) {
    final err = Theme.of(context).colorScheme.error;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 8, AppSpace.page, 0),
      child: Pressable(
        semanticLabel: '$count overdue. Show overdue tasks',
        onTap: () => setState(() => _view = TaskView.overdue),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: err.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(AppRadius.tile),
          ),
          child: Row(
            children: [
              Icon(CupertinoIcons.exclamationmark_circle, size: 18, color: err),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '$count overdue ${count == 1 ? 'task' : 'tasks'}',
                  style: AppType.subhead.copyWith(color: err, fontWeight: FontWeight.w600),
                ),
              ),
              Icon(CupertinoIcons.chevron_forward, size: 14, color: err),
            ],
          ),
        ),
      ),
    );
  }

  Widget _rescheduleAll(BuildContext context, WorkspaceStore store, List<TaskItem> tasks) {
    final c = context.colors;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.page - 8, 4, 0, 0),
        child: CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          onPressed: () {
            final before = {for (final t in tasks) t: t.due};
            final today = _today();
            for (final t in tasks) {
              t.due = today;
              store.updateTask(t);
            }
            Haptics.medium();
            showUndoToast(context, 'Moved ${tasks.length} to today', () {
              for (final e in before.entries) {
                e.key.due = e.value;
                store.updateTask(e.key);
              }
            });
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(CupertinoIcons.calendar_today, size: 16, color: c.accent),
              const SizedBox(width: 6),
              Text(
                'Move all to today',
                style: AppType.subhead.copyWith(color: c.accent, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _clearCompleted(BuildContext context, WorkspaceStore store) {
    final c = context.colors;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.page - 8, 4, 0, 0),
        child: CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          onPressed: () async {
            final ok = await confirmDestructive(
              context,
              title: 'Clear all completed tasks?',
              action: 'Clear Completed',
            );
            if (!ok || !context.mounted) return;
            final undo = store.clearCompleted();
            showUndoToast(context, 'Completed tasks cleared', undo);
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(CupertinoIcons.trash, size: 16, color: c.inkSecondary),
              const SizedBox(width: 6),
              Text('Clear completed', style: AppType.subhead.copyWith(color: c.inkSecondary)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _empty(BuildContext context, WorkspaceStore store) {
    final filtered = _filter.isActive;
    final (icon, title, message) = filtered
        ? (CupertinoIcons.line_horizontal_3_decrease, 'No matching tasks', 'Try removing a filter.')
        : switch (_view) {
            TaskView.today => (CupertinoIcons.sun_max, 'Nothing due today', 'Enjoy the calm, or plan something above.'),
            TaskView.upcoming => (
              CupertinoIcons.calendar,
              'Nothing scheduled',
              'Tasks with future due dates appear here.',
            ),
            TaskView.overdue => (CupertinoIcons.checkmark_seal, 'You\'re all caught up', 'No overdue tasks.'),
            TaskView.completed => (
              CupertinoIcons.checkmark_circle,
              'Nothing completed yet',
              'Finished tasks are kept here.',
            ),
            TaskView.all => (CupertinoIcons.checkmark_circle, 'A clear list', 'Add a task above to get started.'),
          };
    return Padding(
      padding: const EdgeInsets.only(top: 40),
      child: EmptyState(
        icon: icon,
        title: title,
        message: message,
        action: filtered
            ? SizedBox(
                width: 200,
                child: SecondaryButton(
                  label: 'Clear filters',
                  onPressed: () => setState(() => _filter = const TaskFilter()),
                ),
              )
            : null,
      ),
    );
  }

  // ---------- Lists ----------

  List<Widget> _list(BuildContext context, WorkspaceStore store, List<TaskItem> tasks) {
    final groups = _groups(store, tasks);
    return [
      const SliverToBoxAdapter(child: SizedBox(height: 4)),
      for (final (title, items, color, collapsible) in groups) ...[
        if (title != null)
          SliverToBoxAdapter(
            child: _GroupHeader(
              title: title,
              count: items.length,
              color: color,
              collapsed: collapsible ? !_showCompletedInAll : null,
              onToggle: collapsible ? () => setState(() => _showCompletedInAll = !_showCompletedInAll) : null,
            ),
          ),
        if (!collapsible || _showCompletedInAll)
          SliverList.builder(
            itemCount: items.length,
            itemBuilder: (_, i) => _SwipeTask(key: ValueKey(items[i].id), task: items[i]),
          ),
      ],
    ];
  }

  /// Splits a view into titled groups: (title, tasks, colour, collapsible).
  List<(String?, List<TaskItem>, Color?, bool)> _groups(WorkspaceStore store, List<TaskItem> tasks) {
    final today = _today();
    DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
    final err = Theme.of(context).colorScheme.error;

    if (_view == TaskView.completed) {
      final byDay = <DateTime, List<TaskItem>>{};
      for (final t in tasks) {
        byDay.putIfAbsent(day(t.completedAt ?? t.createdAt), () => []).add(t);
      }
      return [for (final e in byDay.entries) (Fmt.relativeDay(e.key), e.value, null, false)];
    }
    if (_sort != TaskSort.due) {
      if (_view != TaskView.all) return [(null, tasks, null, false)];
      final open = tasks.where((t) => !t.done).toList();
      final done = tasks.where((t) => t.done).toList();
      return [(null, open, null, false), if (done.isNotEmpty) ('Completed', done, null, true)];
    }
    switch (_view) {
      case TaskView.upcoming:
        final byDay = <DateTime, List<TaskItem>>{};
        for (final t in tasks) {
          byDay.putIfAbsent(day(t.due!), () => []).add(t);
        }
        return [
          for (final e in byDay.entries)
            (e.key.difference(today).inDays < 7 ? Fmt.relativeDay(e.key) : Fmt.longDate(e.key), e.value, null, false),
        ];
      case TaskView.all:
        final overdue = tasks.where(store.isOverdue).toList();
        final dueToday = tasks.where(store.isDueToday).toList();
        final upcoming = tasks.where((t) => !t.done && t.due != null && day(t.due!).isAfter(today)).toList();
        final someday = tasks.where((t) => !t.done && t.due == null).toList();
        final done = tasks.where((t) => t.done).toList();
        return [
          if (overdue.isNotEmpty) ('Overdue', overdue, err, false),
          if (dueToday.isNotEmpty) ('Today', dueToday, null, false),
          if (upcoming.isNotEmpty) ('Upcoming', upcoming, null, false),
          if (someday.isNotEmpty) ('No date', someday, null, false),
          if (done.isNotEmpty) ('Completed', done, null, true),
        ];
      default:
        return [(null, tasks, null, false)];
    }
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.title, required this.count, this.color, this.collapsed, this.onToggle});

  final String title;
  final int count;
  final Color? color;
  final bool? collapsed;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final row = Row(
      children: [
        if (collapsed != null) ...[
          AnimatedRotation(
            turns: collapsed! ? 0 : 0.25,
            duration: const Duration(milliseconds: 180),
            child: Icon(CupertinoIcons.chevron_forward, size: 13, color: c.inkSecondary),
          ),
          const SizedBox(width: 6),
        ],
        Text(title, style: AppType.headline.copyWith(color: color ?? c.ink)),
        const SizedBox(width: 6),
        Text('$count', style: AppType.subhead.copyWith(color: c.inkTertiary)),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 16, AppSpace.page, 2),
      child: Semantics(
        header: true,
        button: onToggle != null,
        child: onToggle == null
            ? row
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  Haptics.selection();
                  onToggle!();
                },
                child: SizedBox(height: 36, child: row),
              ),
      ),
    );
  }
}

/// Swipe right to complete (or reopen), left to delete with Undo.
class _SwipeTask extends StatelessWidget {
  const _SwipeTask({super.key, required this.task});

  final TaskItem task;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.read<WorkspaceStore>();
    Widget bg(Color color, IconData icon, String label, Alignment align) => Container(
      color: color,
      alignment: align,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white),
          const SizedBox(height: 2),
          Text(
            label,
            style: AppType.caption.copyWith(color: Colors.white, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
    return Dismissible(
      key: ValueKey('swipe-${task.id}'),
      background: bg(
        c.sage,
        task.done ? CupertinoIcons.arrow_counterclockwise : CupertinoIcons.checkmark_alt,
        task.done ? 'Reopen' : 'Done',
        Alignment.centerLeft,
      ),
      secondaryBackground: bg(
        Theme.of(context).colorScheme.error,
        CupertinoIcons.trash,
        'Delete',
        Alignment.centerRight,
      ),
      confirmDismiss: (dir) async {
        if (dir == DismissDirection.startToEnd) {
          // Completing keeps the row in place briefly instead of removing it.
          task.done ? Haptics.selection() : Haptics.medium();
          final next = store.toggleTask(task);
          if (next != null) showAppSnackBar(context, 'Done. Next: ${Fmt.relativeDay(next)}');
          return false;
        }
        return true;
      },
      onDismissed: (_) {
        Haptics.heavy();
        final undo = store.deleteTask(task);
        showUndoToast(context, 'Task deleted', undo);
      },
      child: TaskRow(task: task),
    );
  }
}
