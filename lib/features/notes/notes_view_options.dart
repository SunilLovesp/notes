import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../state/settings_store.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../tags/tag_widgets.dart';

enum EditedWithin {
  any('Any time', null),
  today('Today', Duration.zero),
  week('Past 7 days', Duration(days: 7)),
  month('Past 30 days', Duration(days: 30));

  const EditedWithin(this.label, this.window);
  final String label;
  final Duration? window;
}

/// Sentinel collection id meaning "notes without a collection".
const unfiledFilter = '__unfiled__';

/// Filters applied on top of the All / Pinned / Favorites status.
@immutable
class NoteFilters {
  const NoteFilters({this.collectionId, this.edited = EditedWithin.any, this.tagIds = const {}});

  /// Null for any collection, [unfiledFilter] for unfiled, otherwise a collection id.
  final String? collectionId;
  final EditedWithin edited;

  /// Notes must have at least one of these tags (empty = any).
  final Set<String> tagIds;

  bool get isActive => collectionId != null || edited != EditedWithin.any || tagIds.isNotEmpty;

  NoteFilters copyWith({String? Function()? collectionId, EditedWithin? edited, Set<String>? tagIds}) => NoteFilters(
    collectionId: collectionId != null ? collectionId() : this.collectionId,
    edited: edited ?? this.edited,
    tagIds: tagIds ?? this.tagIds,
  );

  bool matches(Note n, {Set<String>? collectionIds}) {
    if (tagIds.isNotEmpty && !n.tagIds.any(tagIds.contains)) return false;
    if (collectionId == unfiledFilter && n.collectionId != null) return false;
    if (collectionId != null && collectionId != unfiledFilter) {
      if (!(collectionIds ?? {collectionId!}).contains(n.collectionId)) return false;
    }
    final window = edited.window;
    if (window != null) {
      final now = DateTime.now();
      final from = window == Duration.zero ? DateTime(now.year, now.month, now.day) : now.subtract(window);
      if (n.updatedAt.isBefore(from)) return false;
    }
    return true;
  }

  /// Labels for active filters, each with a function that clears it.
  List<(String, NoteFilters Function(NoteFilters))> describe(WorkspaceStore store) => [
    if (collectionId == unfiledFilter)
      ('No collection', (f) => f.copyWith(collectionId: () => null))
    else if (collectionId != null)
      (store.collection(collectionId)?.name ?? 'Collection', (f) => f.copyWith(collectionId: () => null)),
    if (edited != EditedWithin.any) (edited.label, (f) => f.copyWith(edited: EditedWithin.any)),
    for (final id in tagIds)
      if (store.tag(id) != null) ('#${store.tag(id)!.name}', (f) => f.copyWith(tagIds: {...f.tagIds}..remove(id))),
  ];
}

Future<void> showNotesViewOptions(
  BuildContext context, {
  required NoteFilters filters,
  required ValueChanged<NoteFilters> onFiltersChanged,
}) {
  return showAppSheet(
    context,
    expand: true,
    builder: (_) => _ViewOptionsSheet(initial: filters, onChanged: onFiltersChanged),
  );
}

class _ViewOptionsSheet extends StatefulWidget {
  const _ViewOptionsSheet({required this.initial, required this.onChanged});

  final NoteFilters initial;
  final ValueChanged<NoteFilters> onChanged;

  @override
  State<_ViewOptionsSheet> createState() => _ViewOptionsSheetState();
}

class _ViewOptionsSheetState extends State<_ViewOptionsSheet> {
  late NoteFilters _filters = widget.initial;

  void _set(NoteFilters f) {
    Haptics.selection();
    setState(() => _filters = f);
    widget.onChanged(f);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final settings = context.watch<SettingsStore>();
    final store = context.watch<WorkspaceStore>();

    Widget label(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 10),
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
                child: Text('View options', style: AppType.title2.copyWith(color: c.ink)),
              ),
              if (_filters.isActive || settings.noteSort != NoteSort.modified)
                CupertinoButton(
                  onPressed: () {
                    settings.setNoteSort(NoteSort.modified);
                    _set(const NoteFilters());
                  },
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
              label('LAYOUT'),
              SizedBox(
                width: double.infinity,
                child: CupertinoSlidingSegmentedControl<NoteLayout>(
                  groupValue: settings.noteLayout,
                  backgroundColor: c.fill,
                  thumbColor: c.card,
                  onValueChanged: (v) {
                    Haptics.selection();
                    if (v != null) settings.setNoteLayout(v);
                  },
                  children: {
                    for (final (l, icon, text) in [
                      (NoteLayout.list, CupertinoIcons.list_bullet, 'List'),
                      (NoteLayout.grid, CupertinoIcons.square_grid_2x2, 'Grid'),
                    ])
                      l: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(icon, size: 16, color: c.ink),
                            const SizedBox(width: 6),
                            Text(text, style: AppType.subhead.copyWith(color: c.ink)),
                          ],
                        ),
                      ),
                  },
                ),
              ),
              label('SORT BY'),
              _Group(
                children: [
                  for (final s in NoteSort.values)
                    _CheckRow(
                      label: s.label,
                      selected: settings.noteSort == s,
                      onTap: () {
                        Haptics.selection();
                        settings.setNoteSort(s);
                      },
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
                    selected: _filters.collectionId == null,
                    onTap: () => _set(_filters.copyWith(collectionId: () => null)),
                  ),
                  _Chip(
                    label: 'No collection',
                    selected: _filters.collectionId == unfiledFilter,
                    onTap: () => _set(_filters.copyWith(collectionId: () => unfiledFilter)),
                  ),
                  for (final col
                      in store.collections.where((x) => !x.isArchive).toList()
                        ..sort((a, b) => store.pathLabel(a.id).compareTo(store.pathLabel(b.id))))
                    _Chip(
                      label: '${col.emoji} ${store.pathLabel(col.id)}',
                      selected: _filters.collectionId == col.id,
                      onTap: () => _set(_filters.copyWith(collectionId: () => col.id)),
                    ),
                ],
              ),
              if (store.tags.isNotEmpty) ...[
                label('TAGS'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final t in [
                      ...store.tags,
                    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())))
                      TagChip(
                        tag: t,
                        selected: _filters.tagIds.contains(t.id),
                        trailing: _filters.tagIds.contains(t.id) ? '✓' : null,
                        onTap: () {
                          final next = {..._filters.tagIds};
                          next.contains(t.id) ? next.remove(t.id) : next.add(t.id);
                          _set(_filters.copyWith(tagIds: next));
                        },
                      ),
                  ],
                ),
              ],
              label('LAST EDITED'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in EditedWithin.values)
                    _Chip(
                      label: e.label,
                      selected: _filters.edited == e,
                      onTap: () => _set(_filters.copyWith(edited: e)),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: AppCard(
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: Divider(color: c.separator),
                  ),
                children[i],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        highlightColor: c.fill,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(label, style: AppType.body.copyWith(color: c.ink, height: 1.2)),
                ),
                if (selected) Icon(CupertinoIcons.checkmark_alt, color: c.accent, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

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
          child: Text(
            label,
            style: AppType.subhead.copyWith(
              color: selected ? c.accent : c.ink,
              fontWeight: selected ? FontWeight.w600 : null,
            ),
          ),
        ),
      ),
    );
  }
}
