import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../navigation.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/items.dart';
import 'task_categories.dart';

/// Sort and filter options for the Tasks views. Changes apply live.
Future<void> showTaskFilters(
  BuildContext context, {
  required TaskFilter filter,
  required TaskSort sort,
  required void Function(TaskFilter filter, TaskSort sort) onChanged,
}) => showAppSheet(
  context,
  expand: true,
  builder: (_) => _TaskFilters(filter: filter, sort: sort, onChanged: onChanged),
);

class _TaskFilters extends StatefulWidget {
  const _TaskFilters({required this.filter, required this.sort, required this.onChanged});

  final TaskFilter filter;
  final TaskSort sort;
  final void Function(TaskFilter, TaskSort) onChanged;

  @override
  State<_TaskFilters> createState() => _TaskFiltersState();
}

class _TaskFiltersState extends State<_TaskFilters> {
  late TaskFilter _filter = widget.filter;
  late TaskSort _sort = widget.sort;

  void _apply({TaskFilter? filter, TaskSort? sort}) {
    Haptics.selection();
    setState(() {
      _filter = filter ?? _filter;
      _sort = sort ?? _sort;
    });
    widget.onChanged(_filter, _sort);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final col = store.collection(_filter.collectionId);

    Widget label(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
      child: Semantics(
        header: true,
        child: Text(t, style: AppType.overline.copyWith(color: c.inkTertiary)),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text('Filter and sort', style: AppType.title2.copyWith(color: c.ink)),
              ),
              if (_filter.isActive || _sort != TaskSort.due)
                CupertinoButton(
                  onPressed: () => _apply(filter: const TaskFilter(), sort: TaskSort.due),
                  child: Text('Reset', style: AppType.body.copyWith(color: c.inkSecondary)),
                ),
              CupertinoButton(
                onPressed: () => Navigator.pop(context),
                child: Text(
                  'Done',
                  style: AppType.body.copyWith(color: c.accent, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 40),
            children: [
              label('SORT BY'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in TaskSort.values)
                    _Chip(
                      label: s.label,
                      selected: _sort == s,
                      onTap: () => _apply(sort: s),
                    ),
                ],
              ),
              label('PRIORITY'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in TaskPriority.values.reversed)
                    _Chip(
                      label: p.label,
                      icon: p == TaskPriority.none ? null : CupertinoIcons.flag_fill,
                      iconColor: p == TaskPriority.none ? null : priorityColor(context, p),
                      selected: _filter.priorities.contains(p),
                      onTap: () {
                        final next = {..._filter.priorities};
                        next.contains(p) ? next.remove(p) : next.add(p);
                        _apply(filter: _filter.copyWith(priorities: next));
                      },
                    ),
                ],
              ),
              Row(
                children: [
                  Expanded(child: label('CATEGORY')),
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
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
                  _Chip(
                    label: 'Any',
                    selected: _filter.categoryId == null,
                    onTap: () => _apply(filter: _filter.copyWith(categoryId: () => null)),
                  ),
                  for (final cat in store.categories)
                    _Chip(
                      label: '${cat.emoji} ${cat.name}',
                      selected: _filter.categoryId == cat.id,
                      onTap: () => _apply(filter: _filter.copyWith(categoryId: () => cat.id)),
                    ),
                ],
              ),
              label('COLLECTION'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _Chip(
                    label: 'Any',
                    selected: col == null,
                    onTap: () => _apply(filter: _filter.copyWith(collectionId: () => null)),
                  ),
                  _Chip(
                    label: col == null ? 'Choose…' : '${col.emoji} ${store.pathLabel(col.id)}',
                    icon: col == null ? CupertinoIcons.folder : null,
                    selected: col != null,
                    onTap: () async {
                      final r = await pickCollection(context, current: _filter.collectionId, title: 'Show tasks in');
                      if (r != null && r.id != null) _apply(filter: _filter.copyWith(collectionId: () => r.id));
                    },
                  ),
                ],
              ),
              label('LINKS'),
              AppCard(
                padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
                child: Row(
                  children: [
                    Icon(CupertinoIcons.link, size: 18, color: c.inkSecondary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('Only tasks linked to notes', style: AppType.body.copyWith(color: c.ink)),
                    ),
                    CupertinoSwitch(
                      value: _filter.linkedToNotes,
                      activeTrackColor: c.accent,
                      onChanged: (v) => _apply(filter: _filter.copyWith(linkedToNotes: v)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap, this.icon, this.iconColor});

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
        onTap: onTap,
        haptic: false,
        semanticLabel: label,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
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
