import 'package:flutter/cupertino.dart';
import 'package:flutter/semantics.dart';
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
import '../../premium/paywall.dart';
import '../../premium/plus.dart';
import '../notes/note_actions.dart';
import '../search/smart_lists.dart';
import 'folder_actions.dart';
import 'folder_row.dart';
import 'organize_dnd.dart';

class CollectionsScreen extends StatefulWidget {
  const CollectionsScreen({super.key});

  @override
  State<CollectionsScreen> createState() => _CollectionsScreenState();
}

class _CollectionsScreenState extends State<CollectionsScreen> {
  final _expanded = <String>{};
  String _query = '';

  void _toggle(String id) {
    Haptics.selection();
    setState(() => _expanded.contains(id) ? _expanded.remove(id) : _expanded.add(id));
  }

  /// Folder tree flattened into rows, honouring which folders are expanded.
  List<(Collection, int)> _treeRows(WorkspaceStore store) {
    final rows = <(Collection, int)>[];
    void walk(String? parent, int depth) {
      for (final c in store.childrenOf(parent)) {
        rows.add((c, depth));
        if (_expanded.contains(c.id)) walk(c.id, depth + 1);
      }
    }

    walk(null, 0);
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final favorites = store.favoriteCollections;
    final rows = _treeRows(store);
    final searching = _query.trim().isNotEmpty;

    return LargeTitlePage(
      title: 'Collections',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          NavIconButton(
            icon: CupertinoIcons.arrow_up_arrow_down,
            label: 'Sort collections, ${store.rootSort.label}',
            onPressed: () => pickFolderSort(context, null),
          ),
          NavIconButton(
            icon: CupertinoIcons.folder_badge_plus,
            label: 'New collection',
            onPressed: () => createCollection(context),
          ),
        ],
      ),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 8, AppSpace.page, 8),
            child: CupertinoSearchTextField(
              placeholder: 'Search collections and notes',
              backgroundColor: c.fill,
              style: AppType.body.copyWith(color: c.ink),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
        ),
        if (searching)
          ..._searchResults(context, store)
        else ...[
          if (favorites.isNotEmpty) ...[
            const SliverToBoxAdapter(child: SizedBox(height: 12)),
            const SliverToBoxAdapter(child: SectionHeader('Favorites')),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 120 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.8),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
                  itemCount: favorites.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (_, i) => CollectionTile(collection: favorites[i], width: 150),
                ),
              ),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
          SliverToBoxAdapter(
            child: SectionHeader(
              'All collections',
              trailing: Text(store.rootSort.label, style: AppType.footnote.copyWith(color: c.inkTertiary)),
            ),
          ),
          SliverToBoxAdapter(
            child: OrgDropBanner(
              label: (item) => 'Move "${item.label}" to the top level',
              canAccept: (item) => item is FolderItem && item.folder.parentId != null,
              onDrop: (item) {
                final f = (item as FolderItem).folder;
                final before = f.parentId;
                store.moveCollection(f, null);
                showUndoToast(context, 'Moved "${f.name}" to the top level', () => store.moveCollection(f, before));
              },
            ),
          ),
          SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final (folder, depth) = rows[i];
              final hasChildren = store.childrenOf(folder.id).isNotEmpty;
              return OrgDropTarget(
                key: ValueKey(folder.id),
                allowInto: !folder.isArchive,
                allowReorder: !folder.isArchive,
                canAccept: (item, zone) => canDropOnFolder(store, item, folder, zone),
                onDrop: (item, zone) {
                  dropOnFolder(context, store, item, folder, zone);
                  if (zone == DropZone.into) setState(() => _expanded.add(folder.id));
                },
                child: Semantics(
                  // VoiceOver alternatives to dragging.
                  customSemanticsActions: {
                    const CustomSemanticsAction(label: 'Folder options'): () => showFolderActions(context, folder),
                    ..._moveActions(store, folder),
                  },
                  child: folder.isArchive
                      ? FolderRow(folder: folder, depth: depth, onTap: () => openCollection(context, folder))
                      : OrgDraggable(
                          item: FolderItem(folder),
                          onMenu: () => showFolderActions(context, folder),
                          child: FolderRow(
                            folder: folder,
                            depth: depth,
                            expanded: hasChildren ? _expanded.contains(folder.id) : null,
                            onToggleExpanded: () => _toggle(folder.id),
                            onTap: () => openCollection(context, folder),
                          ),
                        ),
                ),
              );
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
          SliverToBoxAdapter(
            child: SectionHeader('Smart lists', trailing: store.savedSearches.isEmpty ? const PlusBadge() : null),
          ),
          if (store.savedSearches.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 0),
                child: Pressable(
                  semanticLabel: 'About smart lists',
                  onTap: () => _aboutSmartLists(context),
                  child: AppCard(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Icon(CupertinoIcons.sparkles, color: c.accent),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Save any search — like tag:work is:open — as a list that stays up to date.',
                            style: AppType.subhead.copyWith(color: c.inkSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else
            SliverList.list(children: [for (final s in store.savedSearches) SmartListRow(search: s)]),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.page, 16, AppSpace.page, 0),
              child: Text(
                'Long-press a collection to drag it into another one or to reorder. '
                'Drop notes onto a collection to move them.',
                style: AppType.footnote.copyWith(color: c.inkTertiary),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _aboutSmartLists(BuildContext context) async {
    if (!await requirePlus(context, PlusFeature.smartLists) || !context.mounted) return;
    openSearch(context);
    showAppSnackBar(context, 'Search for something, then tap the bookmark to save it');
  }

  Map<CustomSemanticsAction, VoidCallback> _moveActions(WorkspaceStore store, Collection folder) {
    if (folder.isArchive) return const {};
    final siblings = store.childrenOf(folder.parentId).where((x) => !x.isArchive).toList();
    final i = siblings.indexOf(folder);
    return {
      if (i > 0)
        const CustomSemanticsAction(label: 'Move up'): () =>
            store.reorderCollection(folder, siblings[i - 1], before: true),
      if (i >= 0 && i < siblings.length - 1)
        const CustomSemanticsAction(label: 'Move down'): () =>
            store.reorderCollection(folder, siblings[i + 1], before: false),
    };
  }

  List<Widget> _searchResults(BuildContext context, WorkspaceStore store) {
    final c = context.colors;
    final q = _query.trim().toLowerCase();
    final folders = store.collections.where((f) => f.name.toLowerCase().contains(q)).toList()
      ..sort((a, b) => store.pathLabel(a.id).compareTo(store.pathLabel(b.id)));
    final notes = store.search(q).notes;
    Widget header(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 16, AppSpace.page, 6),
      child: Semantics(
        header: true,
        child: Text(t.toUpperCase(), style: AppType.overline.copyWith(color: c.inkTertiary)),
      ),
    );
    if (folders.isEmpty && notes.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 40),
            child: EmptyState(
              icon: CupertinoIcons.search,
              title: 'No results',
              message: 'Nothing matches "${_query.trim()}".',
            ),
          ),
        ),
      ];
    }
    return [
      if (folders.isNotEmpty) ...[
        SliverToBoxAdapter(child: header('Collections')),
        SliverList.list(
          children: [
            for (final f in folders)
              FolderRow(
                folder: f,
                subtitle: f.parentId == null ? null : 'In ${store.pathLabel(f.parentId)}',
                onTap: () => openCollection(context, f),
              ),
          ],
        ),
      ],
      if (notes.isNotEmpty) ...[
        SliverToBoxAdapter(child: header('Notes')),
        SliverList.list(children: [for (final n in notes) NoteRow(note: n)]),
      ],
    ];
  }
}
