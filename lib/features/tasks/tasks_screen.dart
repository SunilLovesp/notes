import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../navigation.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/items.dart';
import '../../widgets/large_title_page.dart';

class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  bool _showCompleted = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);

    final open = store.tasks.where((t) => !t.done).toList()
      ..sort((a, b) {
        if (a.due == null && b.due == null) return b.priority.index.compareTo(a.priority.index);
        if (a.due == null) return 1;
        if (b.due == null) return -1;
        final byDate = a.due!.compareTo(b.due!);
        return byDate != 0 ? byDate : b.priority.index.compareTo(a.priority.index);
      });
    final overdue = open.where((t) => t.due != null && day(t.due!).isBefore(today)).toList();
    final dueToday = open.where((t) => t.due != null && day(t.due!) == today).toList();
    final upcoming = open.where((t) => t.due != null && day(t.due!).isAfter(today)).toList();
    final someday = open.where((t) => t.due == null).toList();
    final completed = store.tasks.where((t) => t.done).toList()
      ..sort((a, b) => (b.completedAt ?? b.createdAt).compareTo(a.completedAt ?? a.createdAt));

    List<Widget> group(String title, List<TaskItem> tasks, {Color? color}) => [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 20, AppSpace.page, 4),
          child: Semantics(
            header: true,
            child: Row(
              children: [
                Text(title, style: AppType.headline.copyWith(color: color ?? c.ink)),
                const SizedBox(width: 6),
                Text('${tasks.length}', style: AppType.subhead.copyWith(color: c.inkTertiary)),
              ],
            ),
          ),
        ),
      ),
      SliverList.list(children: [for (final t in tasks) _SwipeTask(task: t)]),
    ];

    return LargeTitlePage(
      title: 'Tasks',
      trailing: NavIconButton(
        icon: CupertinoIcons.plus_circle,
        label: 'New task',
        onPressed: () => createTask(context),
      ),
      slivers: [
        if (open.isEmpty && completed.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: CupertinoIcons.checkmark_circle,
              title: 'A clear list',
              message: 'Add tasks with due dates and reminders to stay on track.',
              action: SizedBox(
                width: 200,
                child: PrimaryButton(label: 'New task', onPressed: () => createTask(context)),
              ),
            ),
          )
        else ...[
          if (open.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(top: 16),
                child: EmptyHint(icon: CupertinoIcons.sparkles, message: 'All done. Nice work.'),
              ),
            ),
          if (overdue.isNotEmpty) ...group('Overdue', overdue, color: Theme.of(context).colorScheme.error),
          if (dueToday.isNotEmpty) ...group('Today', dueToday),
          if (upcoming.isNotEmpty) ...group('Upcoming', upcoming),
          if (someday.isNotEmpty) ...group('No date', someday),
          if (completed.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(AppSpace.page - 8, 16, AppSpace.page, 0),
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  alignment: Alignment.centerLeft,
                  onPressed: () {
                    Haptics.selection();
                    setState(() => _showCompleted = !_showCompleted);
                  },
                  child: Row(
                    children: [
                      AnimatedRotation(
                        turns: _showCompleted ? 0.25 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: Icon(CupertinoIcons.chevron_forward, size: 14, color: c.inkSecondary),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Completed (${completed.length})',
                        style: AppType.subhead.copyWith(color: c.inkSecondary, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_showCompleted) SliverList.list(children: [for (final t in completed) _SwipeTask(task: t)]),
          ],
        ],
      ],
    );
  }
}

class _SwipeTask extends StatelessWidget {
  const _SwipeTask({required this.task});

  final TaskItem task;

  @override
  Widget build(BuildContext context) {
    final store = context.read<WorkspaceStore>();
    return Dismissible(
      key: ValueKey(task.id),
      direction: DismissDirection.endToStart,
      background: Container(
        color: Theme.of(context).colorScheme.error,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Icon(CupertinoIcons.trash, color: Colors.white),
      ),
      onDismissed: (_) {
        Haptics.heavy();
        store.deleteTask(task);
        showToast(context, 'Task deleted');
      },
      child: TaskRow(task: task),
    );
  }
}
