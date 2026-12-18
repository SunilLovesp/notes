import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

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
import '../shell/app_shell.dart';
import '../tags/tags_screen.dart';
import 'note_actions.dart';
import 'note_bin_screen.dart';
import 'notes_view_options.dart';

enum _Status { all, pinned, favorites }

class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  _Status _status = _Status.all;
  NoteFilters _filters = const NoteFilters();

  bool _selecting = false;
  final Set<String> _selected = {};

  CupertinoTabController? _tabs;
  ShellChrome? _chrome;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _chrome = context.read<ShellChrome?>();
    final tabs = context.read<CupertinoTabController?>();
    if (tabs != _tabs) {
      _tabs?.removeListener(_onTabChanged);
      _tabs = tabs?..addListener(_onTabChanged);
    }
  }

  @override
  void dispose() {
    _tabs?.removeListener(_onTabChanged);
    super.dispose();
  }

  // Leaving the tab ends multi-select so the + button doesn't stay hidden elsewhere.
  void _onTabChanged() {
    if (_selecting && _tabs!.index != AppTab.notes.index) _setSelecting(false);
  }

  void _setSelecting(bool v, {Note? initial}) {
    setState(() {
      _selecting = v;
      _selected.clear();
      if (initial != null) _selected.add(initial.id);
    });
    _chrome?.fabHidden = v;
    Haptics.selection();
  }

  void _toggle(Note n) {
    Haptics.selection();
    setState(() => _selected.contains(n.id) ? _selected.remove(n.id) : _selected.add(n.id));
  }

  List<Note> _visibleNotes(WorkspaceStore store, NoteSort sort) {
    // Filtering by a collection includes its sub-folders.
    final colId = _filters.collectionId;
    final ids = colId == null ? null : {colId, ...store.childrenOf(colId).map((c) => c.id)};
    final notes = store.notesByRecent.where((n) {
      if (_status == _Status.pinned && !n.pinned) return false;
      if (_status == _Status.favorites && !n.favorite) return false;
      return _filters.matches(n, collectionIds: ids);
    }).toList();
    sort.apply(notes);
    return notes;
  }

  Future<void> _more() async {
    final store = context.read<WorkspaceStore>();
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) {
        CupertinoActionSheetAction item(String label, VoidCallback run) => CupertinoActionSheetAction(
          onPressed: () {
            Navigator.pop(ctx);
            run();
          },
          child: Text(label),
        );
        return CupertinoActionSheet(
          actions: [
            item('Select Notes', () => _setSelecting(true)),
            item('View Options', _openViewOptions),
            item(
              'Manage Tags',
              () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => const TagsScreen())),
            ),
            item('Archive (${store.archivedNotes.length})', () => _openBin(NoteBin.archive)),
            item('Recently Deleted (${store.trashedNotes.length})', () => _openBin(NoteBin.trash)),
          ],
          cancelButton: CupertinoActionSheetAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        );
      },
    );
  }

  void _openViewOptions() =>
      showNotesViewOptions(context, filters: _filters, onFiltersChanged: (f) => setState(() => _filters = f));

  void _openBin(NoteBin bin) => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => NoteBinScreen(bin: bin)));

  // ---------- Bulk actions ----------

  List<Note> _selectedNotes(WorkspaceStore store) => _selected.map(store.note).whereType<Note>().toList();

  void _bulk(void Function(List<Note> notes) action) {
    final notes = _selectedNotes(context.read<WorkspaceStore>());
    if (notes.isEmpty) return;
    _setSelecting(false);
    action(notes);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final settings = context.watch<SettingsStore>();
    final notes = _visibleNotes(store, settings.noteSort);
    // Drop selections that disappeared (e.g. deleted elsewhere).
    _selected.removeWhere((id) => store.note(id)?.isActive != true);

    // Pinned notes get their own group in "All", like a notebook's front pages.
    final grouped = _status == _Status.all && notes.any((n) => n.pinned) && notes.any((n) => !n.pinned);
    final pinned = grouped ? notes.where((n) => n.pinned).toList() : <Note>[];
    final others = grouped ? notes.where((n) => !n.pinned).toList() : notes;
    final allSelected = notes.isNotEmpty && notes.every((n) => _selected.contains(n.id));
    final isGrid = settings.noteLayout == NoteLayout.grid;

    Widget section(String? title, List<Note> items) => SliverMainAxisGroup(
      slivers: [
        if (title != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.page, 8, AppSpace.page, 6),
              child: Semantics(
                header: true,
                child: Text(title.toUpperCase(), style: AppType.overline.copyWith(color: c.inkTertiary)),
              ),
            ),
          ),
        if (isGrid) _grid(items) else _list(items),
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
      ],
    );

    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) _setSelecting(false);
      },
      child: Stack(
        children: [
          LargeTitlePage(
            title: _selecting ? (_selected.isEmpty ? 'Select Notes' : '${_selected.length} Selected') : 'Notes',
            leading: _selecting
                ? CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: notes.isEmpty
                        ? null
                        : () {
                            Haptics.selection();
                            setState(() => allSelected ? _selected.clear() : _selected.addAll(notes.map((n) => n.id)));
                          },
                    child: Text(allSelected ? 'Deselect All' : 'Select All'),
                  )
                : null,
            trailing: _selecting
                ? CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => _setSelecting(false),
                    child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w600)),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      NavIconButton(icon: CupertinoIcons.search, label: 'Search', onPressed: () => openSearch(context)),
                      NavIconButton(icon: CupertinoIcons.ellipsis_circle, label: 'More', onPressed: _more),
                      NavIconButton(
                        icon: CupertinoIcons.square_pencil,
                        label: 'New note',
                        onPressed: () => createAndOpenNote(context),
                      ),
                    ],
                  ),
            bottomPadding: _selecting ? 150 : 120,
            slivers: [
              SliverToBoxAdapter(child: _controls(context, settings, notes.length)),
              if (notes.isEmpty)
                SliverFillRemaining(hasScrollBody: false, child: _empty(context, store))
              else ...[
                if (grouped) section('Pinned', pinned),
                section(grouped ? 'Notes' : null, others),
              ],
              if (!_selecting) SliverToBoxAdapter(child: _binLinks(context, store)),
            ],
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: MediaQuery.paddingOf(context).bottom + 10,
            child: IgnorePointer(
              ignoring: !_selecting,
              child: AnimatedSlide(
                offset: _selecting ? Offset.zero : const Offset(0, 1.6),
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: _selecting ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: _selectionBar(context, store),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------- Pieces ----------

  Widget _controls(BuildContext context, SettingsStore settings, int count) {
    final c = context.colors;
    final isGrid = settings.noteLayout == NoteLayout.grid;
    final store = context.read<WorkspaceStore>();
    final chips = _filters.describe(store);

    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 12, AppSpace.page - 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: CupertinoSlidingSegmentedControl<_Status>(
                  groupValue: _status,
                  backgroundColor: c.fill,
                  thumbColor: c.card,
                  onValueChanged: (v) {
                    Haptics.selection();
                    setState(() => _status = v ?? _Status.all);
                  },
                  children: {
                    for (final f in _Status.values)
                      f: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          switch (f) {
                            _Status.all => 'All',
                            _Status.pinned => 'Pinned',
                            _Status.favorites => 'Favorites',
                          },
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.subhead.copyWith(color: c.ink),
                        ),
                      ),
                  },
                ),
              ),
              const SizedBox(width: 4),
              NavIconButton(
                icon: isGrid ? CupertinoIcons.list_bullet : CupertinoIcons.square_grid_2x2,
                label: isGrid ? 'Show as list' : 'Show as grid',
                onPressed: () {
                  Haptics.selection();
                  settings.setNoteLayout(isGrid ? NoteLayout.list : NoteLayout.grid);
                },
              ),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  NavIconButton(
                    icon: CupertinoIcons.slider_horizontal_3,
                    label: _filters.isActive ? 'Sort and filter, filters on' : 'Sort and filter',
                    onPressed: _openViewOptions,
                  ),
                  if (_filters.isActive)
                    Positioned(
                      right: 4,
                      top: 10,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '$count ${count == 1 ? 'note' : 'notes'} · ${settings.noteSort.label}',
                style: AppType.footnote.copyWith(color: c.inkTertiary),
              ),
              for (final (label, clear) in chips)
                Pressable(
                  onTap: () => setState(() => _filters = clear(_filters)),
                  semanticLabel: 'Filter $label. Remove',
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(8, 3, 6, 3),
                    decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(6)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            label,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.caption.copyWith(color: c.accent, fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(CupertinoIcons.xmark, size: 10, color: c.accent),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _list(List<Note> notes) {
    final c = context.colors;
    return SliverList.separated(
      itemCount: notes.length,
      itemBuilder: (_, i) {
        final n = notes[i];
        final row = NoteRow(
          note: n,
          selected: _selecting ? _selected.contains(n.id) : null,
          onTap: _selecting ? () => _toggle(n) : null,
          onLongPress: _selecting
              ? () => _toggle(n)
              : () => showNoteActions(context, n, onSelect: () => _setSelecting(true, initial: n)),
        );
        return _selecting ? row : _SwipeActions(note: n, child: row);
      },
      separatorBuilder: (_, _) => Padding(
        padding: EdgeInsets.only(left: _selecting ? 102 : 68),
        child: Divider(color: c.separator),
      ),
    );
  }

  Widget _grid(List<Note> notes) {
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) => SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: (constraints.crossAxisExtent / 180).floor().clamp(2, 6),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            mainAxisExtent: 196 * scale,
          ),
          delegate: SliverChildBuilderDelegate((context, i) {
            final n = notes[i];
            return NoteGridCard(
              note: n,
              selected: _selecting ? _selected.contains(n.id) : null,
              onTap: _selecting ? () => _toggle(n) : null,
              onLongPress: _selecting
                  ? () => _toggle(n)
                  : () => showNoteActions(context, n, onSelect: () => _setSelecting(true, initial: n)),
            );
          }, childCount: notes.length),
        ),
      ),
    );
  }

  Widget _empty(BuildContext context, WorkspaceStore store) {
    final filtered = _filters.isActive || _status != _Status.all;
    if (filtered && store.notesByRecent.isNotEmpty) {
      return EmptyState(
        icon: CupertinoIcons.line_horizontal_3_decrease,
        title: 'No matching notes',
        message: _status == _Status.pinned
            ? 'Long-press a note and choose Pin to keep it here.'
            : _status == _Status.favorites
            ? 'Long-press a note to add it to your favorites.'
            : 'Try a different filter.',
        action: _filters.isActive
            ? SizedBox(
                width: 200,
                child: SecondaryButton(
                  label: 'Clear filters',
                  onPressed: () => setState(() => _filters = const NoteFilters()),
                ),
              )
            : null,
      );
    }
    return EmptyState(
      icon: CupertinoIcons.doc_text,
      title: 'No notes yet',
      message: 'Capture your first idea. It only takes a second.',
      action: SizedBox(
        width: 200,
        child: PrimaryButton(label: 'New note', onPressed: () => createAndOpenNote(context)),
      ),
    );
  }

  Widget _binLinks(BuildContext context, WorkspaceStore store) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: GroupedSection(
        children: [
          GroupedRow(
            icon: CupertinoIcons.archivebox,
            iconColor: context.colors.blue,
            title: 'Archive',
            value: '${store.archivedNotes.length}',
            onTap: () => _openBin(NoteBin.archive),
          ),
          GroupedRow(
            icon: CupertinoIcons.trash,
            iconColor: context.colors.inkSecondary,
            title: 'Recently Deleted',
            value: '${store.trashedNotes.length}',
            onTap: () => _openBin(NoteBin.trash),
          ),
        ],
      ),
    );
  }

  Widget _selectionBar(BuildContext context, WorkspaceStore store) {
    final c = context.colors;
    final selected = _selectedNotes(store);
    final enabled = selected.isNotEmpty;
    final allPinned = enabled && selected.every((n) => n.pinned);
    final allFav = enabled && selected.every((n) => n.favorite);

    final actions = [
      (
        allPinned ? CupertinoIcons.pin_slash : CupertinoIcons.pin,
        allPinned ? 'Unpin' : 'Pin',
        false,
        () => _bulk((ns) => store.setPinned(ns, !allPinned)),
      ),
      (
        allFav ? CupertinoIcons.star_slash : CupertinoIcons.star,
        allFav ? 'Unfavorite' : 'Favorite',
        false,
        () => _bulk((ns) => store.setFavorite(ns, !allFav)),
      ),
      (CupertinoIcons.folder, 'Move', false, () => _bulk((ns) => moveNotesWithPicker(context, ns))),
      (
        CupertinoIcons.plus_square_on_square,
        'Duplicate',
        false,
        () => _bulk((ns) => duplicateNotesWithToast(context, ns)),
      ),
      (CupertinoIcons.archivebox, 'Archive', false, () => _bulk((ns) => archiveNotesWithUndo(context, ns))),
      (CupertinoIcons.trash, 'Delete', true, () => _bulk((ns) => trashNotesWithUndo(context, ns))),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(AppRadius.card + 2),
        border: Border.all(color: c.cardBorder, width: 0.75),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: Row(
        children: [
          for (final (icon, label, destructive, run) in actions)
            Expanded(
              child: Semantics(
                button: true,
                enabled: enabled,
                label: label,
                excludeSemantics: true,
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  minimumSize: const Size(44, 48),
                  onPressed: enabled ? run : null,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: 22,
                        color: !enabled
                            ? c.inkTertiary.withValues(alpha: 0.5)
                            : destructive
                            ? Theme.of(context).colorScheme.error
                            : c.accent,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                        style: AppType.caption.copyWith(
                          fontSize: 10,
                          color: enabled ? c.inkSecondary : c.inkTertiary.withValues(alpha: 0.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Swipe left to delete, swipe right to archive — both undoable.
class _SwipeActions extends StatelessWidget {
  const _SwipeActions({required this.note, required this.child});

  final Note note;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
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
      key: ValueKey('swipe-${note.id}'),
      background: bg(c.blue, CupertinoIcons.archivebox, 'Archive', Alignment.centerLeft),
      secondaryBackground: bg(
        Theme.of(context).colorScheme.error,
        CupertinoIcons.trash,
        'Delete',
        Alignment.centerRight,
      ),
      onDismissed: (dir) => dir == DismissDirection.startToEnd
          ? archiveNotesWithUndo(context, [note])
          : trashNotesWithUndo(context, [note]),
      child: child,
    );
  }
}
