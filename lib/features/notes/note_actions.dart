import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../editor/block.dart';
import '../../models/models.dart';
import '../../services/attachments.dart';
import '../../services/native_bridge.dart';
import '../../navigation.dart';
import '../../state/workspace_store.dart';
import '../../widgets/common.dart';

String _count(int n) => n == 1 ? 'Note' : '$n notes';

/// Snackbar with an Undo action.
void showUndoToast(BuildContext context, String message, VoidCallback onUndo) {
  showAppSnackBar(
    context,
    message,
    action: SnackBarAction(
      label: 'Undo',
      textColor: Theme.of(context).colorScheme.primary,
      onPressed: () {
        Haptics.selection();
        onUndo();
      },
    ),
  );
}

void trashNotesWithUndo(BuildContext context, List<Note> notes) {
  if (notes.isEmpty) return;
  final store = context.read<WorkspaceStore>();
  Haptics.heavy();
  store.trashNotes(notes);
  showUndoToast(context, '${_count(notes.length)} moved to Recently Deleted', () => store.restoreNotes(notes));
}

void archiveNotesWithUndo(BuildContext context, List<Note> notes, {bool archive = true}) {
  if (notes.isEmpty) return;
  final store = context.read<WorkspaceStore>();
  Haptics.medium();
  store.setArchived(notes, archive);
  showUndoToast(
    context,
    archive ? '${_count(notes.length)} archived' : '${_count(notes.length)} unarchived',
    () => store.setArchived(notes, !archive),
  );
}

void duplicateNotesWithToast(BuildContext context, List<Note> notes) {
  if (notes.isEmpty) return;
  final store = context.read<WorkspaceStore>();
  Haptics.medium();
  final copies = store.duplicateNotes(notes);
  showUndoToast(
    context,
    notes.length == 1 ? 'Note duplicated' : '${notes.length} notes duplicated',
    () => store.deleteNotesPermanently(copies),
  );
}

Future<void> moveNotesWithPicker(BuildContext context, List<Note> notes) async {
  if (notes.isEmpty) return;
  final store = context.read<WorkspaceStore>();
  final current = notes.map((n) => n.archived ? store.archiveCollection?.id : n.collectionId).toSet();
  final r = await pickCollection(context, current: current.length == 1 ? current.first : '\u0000', allowArchive: true);
  if (r == null || !context.mounted) return;
  final previous = {for (final n in notes) n: (n.collectionId, n.archived)};
  store.moveNotes(notes, r.id);
  Haptics.medium();
  final dest = store.collection(r.id);
  showUndoToast(context, 'Moved to ${dest?.name ?? 'No collection'}', () {
    for (final e in previous.entries) {
      store.moveNote(e.key, e.value.$1);
      if (e.value.$2) store.setArchived([e.key], true);
    }
  });
}

Future<void> renameNoteDialog(BuildContext context, Note note) async {
  final controller = TextEditingController(text: note.title);
  final result = await showCupertinoDialog<String>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: const Text('Rename note'),
      content: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: CupertinoTextField(
          controller: controller,
          autofocus: true,
          placeholder: 'Untitled',
          textCapitalization: TextCapitalization.sentences,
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
  if (result != null && context.mounted) {
    context.read<WorkspaceStore>().renameNote(note, result);
    Haptics.selection();
  }
}

Future<bool> confirmPermanentDelete(BuildContext context, int count) async {
  final ok = await showCupertinoModalPopup<bool>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: Text(count == 1 ? 'Delete this note forever?' : 'Delete $count notes forever?'),
      message: const Text('This can\'t be undone.'),
      actions: [
        CupertinoActionSheetAction(
          isDestructiveAction: true,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(count == 1 ? 'Delete Note' : 'Delete $count Notes'),
        ),
      ],
      cancelButton: CupertinoActionSheetAction(
        isDefaultAction: true,
        onPressed: () => Navigator.pop(ctx, false),
        child: const Text('Cancel'),
      ),
    ),
  );
  if (ok == true) Haptics.heavy();
  return ok == true;
}

/// Long-press actions for a note. [onSelect] adds a "Select" entry that enters multi-select.
Future<void> showNoteActions(BuildContext context, Note note, {VoidCallback? onSelect}) async {
  final store = context.read<WorkspaceStore>();
  Haptics.medium();

  (String, VoidCallback, bool) action(String label, VoidCallback run, {bool destructive = false}) =>
      (label, run, destructive);

  final List<(String, VoidCallback, bool)> actions;
  if (note.isTrashed) {
    actions = [
      action('Restore', () {
        store.restoreNotes([note]);
        Haptics.medium();
      }),
      action('Delete Forever', () async {
        if (await confirmPermanentDelete(context, 1)) store.deleteNotesPermanently([note]);
      }, destructive: true),
    ];
  } else if (note.archived) {
    actions = [
      action('Unarchive', () => archiveNotesWithUndo(context, [note], archive: false)),
      action('Duplicate', () => duplicateNotesWithToast(context, [note])),
      action('Delete', () => trashNotesWithUndo(context, [note]), destructive: true),
    ];
  } else {
    actions = [
      action('Rename', () => renameNoteDialog(context, note)),
      action(note.pinned ? 'Unpin' : 'Pin', () => store.togglePin(note)),
      action(note.favorite ? 'Remove from Favorites' : 'Add to Favorites', () => store.toggleFavorite(note)),
      action('Duplicate', () => duplicateNotesWithToast(context, [note])),
      action('Move to…', () => moveNotesWithPicker(context, [note])),
      action('Archive', () => archiveNotesWithUndo(context, [note])),
      if (onSelect != null) action('Select', onSelect),
      action('Delete', () => trashNotesWithUndo(context, [note]), destructive: true),
    ];
  }

  await showCupertinoModalPopup<void>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: Text(note.displayTitle),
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
      cancelButton: CupertinoActionSheetAction(
        isDefaultAction: true,
        onPressed: () => Navigator.pop(ctx),
        child: const Text('Cancel'),
      ),
    ),
  );
}

/// Shares a note through the system share sheet: its text plus any attached files.
Future<void> shareNote(BuildContext context, Note note) async {
  final text = [if (note.title.trim().isNotEmpty) note.title.trim(), blocksToMarkdown(note.blocks)].join('\n\n');
  final files = <String>[
    for (final b in note.blocks)
      if (b.file != null && Attachments.exists(b.file)) await Attachments.exportCopy(b),
  ];
  final shown = await NativeBridge.share(paths: files, text: text);
  if (!shown && !NativeBridge.isIOS && context.mounted) {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) showAppSnackBar(context, 'Copied to clipboard');
  }
}
