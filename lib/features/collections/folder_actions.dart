import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../navigation.dart';
import '../../state/workspace_store.dart';
import '../../widgets/common.dart';
import '../notes/note_actions.dart';
import 'collection_sheet.dart';
import 'organize_dnd.dart';

/// Every action available on a folder, as an action sheet.
Future<void> showFolderActions(
  BuildContext context,
  Collection c, {
  bool includeCreate = true,
  bool leaveOnDelete = false,
}) async {
  final store = context.read<WorkspaceStore>();
  Haptics.medium();
  final actions = <(String, VoidCallback, bool)>[
    if (includeCreate) ...[
      ('New note here', () => createAndOpenNote(context, collectionId: c.id), false),
      if (!c.isArchive) ('New task here', () => createTask(context, collectionId: c.id), false),
      if (!c.isArchive) ('New folder inside', () => createCollection(context, parentId: c.id), false),
    ],
    (c.favorite ? 'Remove from Favorites' : 'Add to Favorites', () => store.toggleCollectionFavorite(c), false),
    if (!c.isArchive) ('Rename', () => renameFolderDialog(context, c), false),
    ('Icon and color', () => showAppSheet(context, builder: (_) => CollectionSheet(collection: c)), false),
    ('Sort by…', () => pickFolderSort(context, c), false),
    if (!c.isArchive) ('Move to…', () => moveFolderWithPicker(context, c), false),
    if (!c.isArchive) ('Delete', () => deleteFolderFlow(context, c, leaveScreen: leaveOnDelete), true),
  ];
  await showCupertinoModalPopup<void>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: Text(c.name),
      message: c.isArchive ? const Text('Notes you archive appear here.') : null,
      actions: [
        for (final (label, run, destructive) in actions)
          CupertinoActionSheetAction(
            isDestructiveAction: destructive,
            onPressed: () {
              Navigator.pop(ctx);
              run();
            },
            child: Text(label),
          ),
      ],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
    ),
  );
}

Future<void> renameFolderDialog(BuildContext context, Collection c) async {
  final controller = TextEditingController(text: c.name);
  final name = await showCupertinoDialog<String>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: const Text('Rename folder'),
      content: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: CupertinoTextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
      ),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx, controller.text),
          child: const Text('Rename'),
        ),
      ],
    ),
  );
  controller.dispose();
  if (name != null && name.trim().isNotEmpty && context.mounted) {
    context.read<WorkspaceStore>().updateCollection(c, name: name);
    Haptics.selection();
  }
}

/// Sort options for a folder's contents, or for the top level when [c] is null.
Future<void> pickFolderSort(BuildContext context, Collection? c) async {
  final store = context.read<WorkspaceStore>();
  final current = c?.sort ?? store.rootSort;
  final sort = await showCupertinoModalPopup<FolderSort>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: Text(c == null ? 'Sort collections' : 'Sort "${c.name}"'),
      message: const Text('Manual keeps the order you set by dragging.'),
      actions: [
        for (final s in FolderSort.values)
          CupertinoActionSheetAction(
            isDefaultAction: s == current,
            onPressed: () => Navigator.pop(ctx, s),
            child: Text(s == current ? '${s.label}  ✓' : s.label),
          ),
      ],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
    ),
  );
  if (sort != null) {
    Haptics.selection();
    store.setFolderSort(c, sort);
  }
}

Future<void> moveFolderWithPicker(BuildContext context, Collection c) async {
  final store = context.read<WorkspaceStore>();
  final r = await pickCollection(
    context,
    title: 'Move "${c.name}" to',
    noneLabel: 'Top level',
    current: c.parentId,
    excluding: {c.id},
  );
  if (r == null || !context.mounted) return;
  final previous = c.parentId;
  final previousOrder = c.order;
  if (store.moveCollection(c, r.id)) {
    Haptics.medium();
    showUndoToast(context, 'Moved to ${store.collection(r.id)?.name ?? 'top level'}', () {
      store.moveCollection(c, previous);
      c.order = previousOrder;
    });
  }
}

/// Asks how to delete a folder, deletes it and offers Undo. [leaveScreen] pops the folder's own page.
Future<void> deleteFolderFlow(BuildContext context, Collection c, {bool leaveScreen = false}) async {
  final store = context.read<WorkspaceStore>();
  final nav = Navigator.of(context);
  final ids = {c.id, ...store.descendantsOf(c.id).map((d) => d.id)};
  final noteCount = store.notes.where((n) => ids.contains(n.collectionId) && !n.isTrashed).length;
  final taskCount = store.tasks.where((t) => ids.contains(t.collectionId)).length;
  final folderCount = ids.length - 1;
  final empty = noteCount == 0 && taskCount == 0 && folderCount == 0;
  String plural(int n, String w) => '$n $w${n == 1 ? '' : 's'}';
  final parts = [
    if (noteCount > 0) plural(noteCount, 'note'),
    if (taskCount > 0) plural(taskCount, 'task'),
    if (folderCount > 0) plural(folderCount, 'folder'),
  ];
  final parentName = store.collection(c.parentId)?.name;

  final choice = await showCupertinoModalPopup<String>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: Text('Delete "${c.name}"?'),
      message: Text(
        empty
            ? 'This folder is empty.'
            : 'It contains ${parts.join(', ')}. You can keep them in ${parentName ?? 'your workspace'} or delete them too.',
      ),
      actions: [
        if (empty)
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, 'keep'),
            child: const Text('Delete Folder'),
          )
        else ...[
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'keep'),
            child: const Text('Delete Folder, Keep Contents'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, 'all'),
            child: const Text('Delete Folder and Contents'),
          ),
        ],
      ],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
    ),
  );
  if (choice == null || !context.mounted) return;
  Haptics.heavy();
  if (leaveScreen) nav.pop();
  final undo = store.deleteCollection(c, keepContents: choice == 'keep');
  final toastContext = nav.context;
  if (!toastContext.mounted) return;
  showUndoToast(
    toastContext,
    choice == 'keep' ? 'Folder deleted' : 'Folder deleted. Notes moved to Recently Deleted',
    undo,
  );
}

// ---------------------------------------------------------------------------
// Drag-and-drop rules shared by the Collections screens
// ---------------------------------------------------------------------------

/// Whether [item] can be dropped on folder [target] in [zone].
bool canDropOnFolder(WorkspaceStore store, OrgItem item, Collection target, DropZone zone) {
  switch (item) {
    case FolderItem(:final folder):
      if (folder.id == target.id) return false;
      if (zone == DropZone.into) return store.canMoveCollection(folder, target.id);
      return !target.isArchive && store.canMoveCollection(folder, target.parentId);
    case NoteItem(:final note):
      // Notes can be dropped into any folder (into the Archive archives them).
      return zone == DropZone.into && note.collectionId != target.id;
  }
}

void dropOnFolder(BuildContext context, WorkspaceStore store, OrgItem item, Collection target, DropZone zone) {
  switch (item) {
    case FolderItem(:final folder):
      if (zone == DropZone.into) {
        final before = folder.parentId;
        if (store.moveCollection(folder, target.id)) {
          showUndoToast(
            context,
            'Moved "${folder.name}" into ${target.name}',
            () => store.moveCollection(folder, before),
          );
        }
      } else {
        store.reorderCollection(folder, target, before: zone == DropZone.before);
      }
    case NoteItem(:final note):
      final before = (note.collectionId, note.archived);
      store.moveNotes([note], target.id);
      showUndoToast(context, target.isArchive ? 'Note archived' : 'Moved to ${target.name}', () {
        store.moveNote(note, before.$1);
        if (before.$2) store.setArchived([note], true);
      });
  }
}
