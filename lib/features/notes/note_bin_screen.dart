import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/items.dart';
import '../../widgets/large_title_page.dart';
import 'note_actions.dart';

enum NoteBin { archive, trash }

/// Archive and Recently Deleted. Both list notes that are hidden from the main lists.
class NoteBinScreen extends StatelessWidget {
  const NoteBinScreen({super.key, required this.bin});

  final NoteBin bin;

  bool get _trash => bin == NoteBin.trash;

  Future<void> _menu(BuildContext context, List<Note> notes) async {
    final store = context.read<WorkspaceStore>();
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              Haptics.medium();
              if (_trash) {
                store.restoreNotes(notes);
                showToast(context, notes.length == 1 ? 'Note restored' : '${notes.length} notes restored');
              } else {
                archiveNotesWithUndo(context, notes, archive: false);
              }
            },
            child: Text(_trash ? 'Restore All' : 'Unarchive All'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () async {
              Navigator.pop(ctx);
              if (_trash) {
                if (await confirmPermanentDelete(context, notes.length)) store.emptyTrash();
              } else {
                trashNotesWithUndo(context, notes);
              }
            },
            child: Text(_trash ? 'Delete All Forever' : 'Delete All'),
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

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final notes = _trash ? store.trashedNotes : store.archivedNotes;

    return LargeTitlePage(
      title: _trash ? 'Recently Deleted' : 'Archive',
      previousPageTitle: 'Notes',
      trailing: notes.isEmpty
          ? null
          : NavIconButton(icon: CupertinoIcons.ellipsis_circle, label: 'More', onPressed: () => _menu(context, notes)),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 8, AppSpace.page, 12),
            child: Text(
              _trash
                  ? 'Notes are permanently deleted after 30 days. Swipe right to restore.'
                  : 'Archived notes are hidden from Home, lists and search. Swipe right to unarchive.',
              style: AppType.footnote.copyWith(color: c.inkSecondary),
            ),
          ),
        ),
        if (notes.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: _trash ? CupertinoIcons.trash : CupertinoIcons.archivebox,
              title: _trash ? 'Nothing deleted' : 'Archive is empty',
              message: _trash
                  ? 'Notes you delete stay here for 30 days.'
                  : 'Archive notes you want to keep but don\'t need every day.',
            ),
          )
        else
          SliverList.separated(
            itemCount: notes.length,
            itemBuilder: (_, i) {
              final n = notes[i];
              final days = store.daysLeftInTrash(n);
              return _BinSwipe(
                note: n,
                trash: _trash,
                child: NoteRow(
                  note: n,
                  meta: _trash
                      ? '${days == 0 ? 'Less than a day' : '$days ${days == 1 ? 'day' : 'days'}'} left'
                      : 'Edited ${Fmt.ago(n.updatedAt)}',
                ),
              );
            },
            separatorBuilder: (_, _) => Padding(
              padding: const EdgeInsets.only(left: 68),
              child: Divider(color: c.separator),
            ),
          ),
      ],
    );
  }
}

class _BinSwipe extends StatelessWidget {
  const _BinSwipe({required this.note, required this.trash, required this.child});

  final Note note;
  final bool trash;
  final Widget child;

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
      key: ValueKey('bin-${note.id}'),
      background: bg(
        c.sage,
        trash ? CupertinoIcons.arrow_counterclockwise : CupertinoIcons.tray_arrow_up,
        trash ? 'Restore' : 'Unarchive',
        Alignment.centerLeft,
      ),
      secondaryBackground: bg(
        Theme.of(context).colorScheme.error,
        CupertinoIcons.trash,
        trash ? 'Delete Forever' : 'Delete',
        Alignment.centerRight,
      ),
      confirmDismiss: (dir) async {
        if (trash && dir == DismissDirection.endToStart) return confirmPermanentDelete(context, 1);
        return true;
      },
      onDismissed: (dir) {
        if (dir == DismissDirection.startToEnd) {
          Haptics.medium();
          if (trash) {
            store.restoreNotes([note]);
            showToast(context, 'Note restored');
          } else {
            archiveNotesWithUndo(context, [note], archive: false);
          }
        } else {
          trash ? store.deleteNotesPermanently([note]) : trashNotesWithUndo(context, [note]);
        }
      },
      child: child,
    );
  }
}
