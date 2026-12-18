import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../navigation.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/items.dart';
import '../../widgets/large_title_page.dart';
import '../notes/note_actions.dart';
import 'folder_actions.dart';
import 'folder_row.dart';
import 'organize_dnd.dart';

class CollectionDetailScreen extends StatefulWidget {
  const CollectionDetailScreen({super.key, required this.collectionId});

  final String collectionId;

  @override
  State<CollectionDetailScreen> createState() => _CollectionDetailScreenState();
}

class _CollectionDetailScreenState extends State<CollectionDetailScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final col = store.collection(widget.collectionId);
    if (col == null) return const Scaffold();
    final parent = store.collection(col.parentId);
    final searching = _query.trim().isNotEmpty;
    final path = store.pathOf(col.parentId);

    return LargeTitlePage(
      title: '${col.emoji}  ${col.name}',
      previousPageTitle: parent?.name ?? 'Collections',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          NavIconButton(
            icon: CupertinoIcons.arrow_up_arrow_down,
            label: 'Sort, ${col.sort.label}',
            onPressed: () => pickFolderSort(context, col),
          ),
          NavIconButton(
            icon: CupertinoIcons.ellipsis_circle,
            label: 'Folder options',
            onPressed: () => showFolderActions(context, col, leaveOnDelete: true),
          ),
        ],
      ),
      slivers: [
        if (path.length > 1)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.page, 4, AppSpace.page, 0),
              child: Text(
                path.map((p) => p.name).join('  ›  '),
                style: AppType.footnote.copyWith(color: c.inkTertiary),
              ),
            ),
          ),
        if (col.isArchive)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.page, 6, AppSpace.page, 0),
              child: Text(
                'Archived notes are hidden from Home, lists and search. Drop or move a note here to archive it.',
                style: AppType.footnote.copyWith(color: c.inkSecondary),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 12, AppSpace.page, 4),
            child: CupertinoSearchTextField(
              placeholder: 'Search in ${col.name}',
              backgroundColor: c.fill,
              style: AppType.body.copyWith(color: c.ink),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
        ),
        SliverToBoxAdapter(child: _upBanner(context, store, col)),
        if (searching) ..._searchResults(context, store, col) else ..._contents(context, store, col),
      ],
    );
  }

  /// While dragging, offers to move the item out of this folder to its parent.
  Widget _upBanner(BuildContext context, WorkspaceStore store, Collection col) {
    final parent = store.collection(col.parentId);
    final destination = parent?.name ?? (col.isArchive ? 'Notes' : 'the top level');
    return OrgDropBanner(
      label: (item) => item is NoteItem && parent == null
          ? (col.isArchive ? 'Unarchive "${item.label}"' : 'Remove "${item.label}" from ${col.name}')
          : 'Move "${item.label}" to $destination',
      canAccept: (item) => switch (item) {
        FolderItem(:final folder) => folder.parentId == col.id,
        NoteItem(:final note) => col.isArchive ? note.archived : note.collectionId == col.id,
      },
      onDrop: (item) {
        switch (item) {
          case FolderItem(:final folder):
            store.moveCollection(folder, col.parentId);
            showUndoToast(
              context,
              'Moved "${folder.name}" to $destination',
              () => store.moveCollection(folder, col.id),
            );
          case NoteItem(:final note):
            final wasArchived = note.archived;
            store.moveNotes([note], col.isArchive ? note.collectionId : col.parentId);
            showUndoToast(context, wasArchived ? 'Note unarchived' : 'Note moved', () {
              store.moveNotes([note], col.id);
              if (wasArchived) store.setArchived([note], true);
            });
        }
      },
    );
  }

  List<Widget> _contents(BuildContext context, WorkspaceStore store, Collection col) {
    final c = context.colors;
    final folders = store.childrenOf(col.id);
    final notes = store.notesIn(col.id);
    final tasks = store.tasksIn(col.id)..sort((a, b) => a.done == b.done ? 0 : (a.done ? 1 : -1));

    return [
      if (!col.isArchive) ...[
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
        SliverToBoxAdapter(
          child: SectionHeader(
            'Folders',
            actionLabel: 'New',
            onAction: () => createCollection(context, parentId: col.id),
          ),
        ),
        if (folders.isEmpty)
          const SliverToBoxAdapter(
            child: EmptyHint(icon: CupertinoIcons.folder, message: 'No folders inside yet.'),
          )
        else
          SliverList.builder(
            itemCount: folders.length,
            itemBuilder: (context, i) {
              final f = folders[i];
              return OrgDropTarget(
                key: ValueKey(f.id),
                allowInto: true,
                canAccept: (item, zone) => canDropOnFolder(store, item, f, zone),
                onDrop: (item, zone) => dropOnFolder(context, store, item, f, zone),
                child: OrgDraggable(
                  item: FolderItem(f),
                  onMenu: () => showFolderActions(context, f),
                  child: FolderRow(folder: f, onTap: () => openCollection(context, f)),
                ),
              );
            },
          ),
      ],
      const SliverToBoxAdapter(child: SizedBox(height: AppSpace.section)),
      SliverToBoxAdapter(
        child: SectionHeader(
          'Notes',
          trailing: Text(col.sort.label, style: AppType.footnote.copyWith(color: c.inkTertiary)),
          actionLabel: 'New',
          onAction: () => createAndOpenNote(context, collectionId: col.id),
        ),
      ),
      if (notes.isEmpty)
        SliverToBoxAdapter(
          child: EmptyHint(
            icon: col.isArchive ? CupertinoIcons.archivebox : CupertinoIcons.doc_text,
            message: col.isArchive ? 'Nothing archived.' : 'No notes here yet.',
          ),
        )
      else
        SliverList.separated(
          itemCount: notes.length,
          itemBuilder: (context, i) {
            final n = notes[i];
            return OrgDropTarget(
              key: ValueKey(n.id),
              allowReorder: !col.isArchive,
              canAccept: (item, zone) => item is NoteItem && item.note.id != n.id && zone != DropZone.into,
              onDrop: (item, zone) => store.reorderNote((item as NoteItem).note, n, before: zone == DropZone.before),
              child: OrgDraggable(
                item: NoteItem(n),
                onMenu: () => showNoteActions(context, n),
                child: NoteRow(note: n, showCollection: col.isArchive, longPress: false),
              ),
            );
          },
          separatorBuilder: (_, _) => Padding(
            padding: const EdgeInsets.only(left: 68),
            child: Divider(color: c.separator),
          ),
        ),
      if (!col.isArchive) ...[
        const SliverToBoxAdapter(child: SizedBox(height: AppSpace.section)),
        SliverToBoxAdapter(
          child: SectionHeader(
            'Tasks',
            actionLabel: 'New',
            onAction: () => createTask(context, collectionId: col.id),
          ),
        ),
        if (tasks.isEmpty)
          const SliverToBoxAdapter(
            child: EmptyHint(icon: CupertinoIcons.checkmark_circle, message: 'No tasks here yet.'),
          )
        else
          SliverList.list(children: [for (final t in tasks) TaskRow(task: t)]),
      ],
    ];
  }

  List<Widget> _searchResults(BuildContext context, WorkspaceStore store, Collection col) {
    final c = context.colors;
    final r = store.searchIn(col.id, _query);
    Widget header(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 16, AppSpace.page, 6),
      child: Semantics(
        header: true,
        child: Text(t.toUpperCase(), style: AppType.overline.copyWith(color: c.inkTertiary)),
      ),
    );
    if (r.notes.isEmpty && r.tasks.isEmpty && r.collections.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 40),
            child: EmptyState(
              icon: CupertinoIcons.search,
              title: 'No results',
              message: 'Nothing in ${col.name} matches "${_query.trim()}".',
            ),
          ),
        ),
      ];
    }
    return [
      if (r.collections.isNotEmpty) ...[
        SliverToBoxAdapter(child: header('Folders')),
        SliverList.list(
          children: [
            for (final f in r.collections)
              FolderRow(
                folder: f,
                subtitle: 'In ${store.pathLabel(f.parentId)}',
                onTap: () => openCollection(context, f),
              ),
          ],
        ),
      ],
      if (r.notes.isNotEmpty) ...[
        SliverToBoxAdapter(child: header('Notes')),
        // Notes in sub-folders show which folder they're in.
        SliverList.list(
          children: [for (final n in r.notes) NoteRow(note: n, showCollection: n.collectionId != col.id)],
        ),
      ],
      if (r.tasks.isNotEmpty) ...[
        SliverToBoxAdapter(child: header('Tasks')),
        SliverList.list(children: [for (final t in r.tasks) TaskRow(task: t)]),
      ],
    ];
  }
}
