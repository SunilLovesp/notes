import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'features/collections/collection_detail_screen.dart';
import 'features/collections/collection_sheet.dart';
import 'features/notes/note_editor_screen.dart';
import 'features/quick_create/quick_create_sheet.dart';
import 'features/search/search_engine.dart';
import 'features/search/search_screen.dart';
import 'features/tasks/task_sheet.dart';
import 'features/templates/templates_screen.dart';
import 'models/models.dart';
import 'features/shell/app_shell.dart';
import 'security/note_lock.dart';
import 'services/system_integration.dart';
import 'state/workspace_store.dart';
import 'theme/app_colors.dart';
import 'theme/app_theme.dart';
import 'widgets/common.dart';

/// The app's root navigator, used to open a task when a reminder notification is tapped.
final rootNavigatorKey = GlobalKey<NavigatorState>();

/// Opens the task or note behind a reminder key (`task:ID` / `note:ID`) from outside the
/// widget tree, e.g. a tapped notification. Returns false if the app isn't ready yet.
bool openReminderTarget(String key) {
  final ctx = rootNavigatorKey.currentContext;
  if (ctx == null) return false;
  final store = ctx.read<WorkspaceStore>();
  final id = key.substring(key.indexOf(':') + 1);
  if (key.startsWith('note:')) {
    final n = store.note(id);
    if (n != null) openNote(ctx, n);
  } else {
    final t = store.task(id);
    if (t != null) openTask(ctx, t);
  }
  return true;
}

/// Opens a note full-screen above the tab bar with the native iOS push transition.
/// Locked notes ask for Face ID / passcode first and are re-encrypted when the editor closes.
Future<void> openNote(BuildContext context, Note note, {bool isNew = false}) async {
  if (note.locked) {
    final err = await context.read<NoteLockService>().open(context.read<WorkspaceStore>(), note);
    if (err != null) {
      if (err.isNotEmpty && context.mounted) showAppSnackBar(context, err);
      return;
    }
    if (!context.mounted) return;
  }
  await Navigator.of(context, rootNavigator: true).push(
    CupertinoPageRoute(
      builder: (_) => NoteEditorScreen(noteId: note.id, isNew: isNew),
    ),
  );
}

Future<void> createAndOpenNote(BuildContext context, {String? collectionId}) {
  final note = context.read<WorkspaceStore>().createNote(collectionId: collectionId);
  return openNote(context, note, isNew: true);
}

Future<void> openTask(BuildContext context, TaskItem task) =>
    showAppSheet(context, expand: true, builder: (_) => TaskSheet(task: task));

Future<void> createTask(
  BuildContext context, {
  String? collectionId,
  DateTime? due,
  String? linkNoteId,
  TaskPriority? priority,
}) => showAppSheet(
  context,
  expand: true,
  builder: (_) =>
      TaskSheet(collectionId: collectionId, initialDue: due, linkNoteId: linkNoteId, initialPriority: priority),
);

/// Collections push inside the current tab so the tab bar stays visible.
Future<void> openCollection(BuildContext context, Collection c) =>
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => CollectionDetailScreen(collectionId: c.id)));

Future<Collection?> createCollection(BuildContext context, {String? parentId}) =>
    showAppSheet<Collection>(context, builder: (_) => CollectionSheet(parentId: parentId));

Future<void> openSearch(BuildContext context, {String query = '', SearchOptions? options}) =>
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder(
        opaque: false,
        transitionDuration: const Duration(milliseconds: 280),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (_, _, _) => SearchScreen(initialQuery: query, initialOptions: options),
        transitionsBuilder: (_, a, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.03),
              end: Offset.zero,
            ).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
            child: child,
          ),
        ),
      ),
    );

/// The template gallery (full screen above the tabs).
Future<void> openTemplates(BuildContext context, {String? collectionId}) => Navigator.of(
  context,
  rootNavigator: true,
).push(CupertinoPageRoute(builder: (_) => TemplateGallery(collectionId: collectionId)));

Future<void> showQuickCreate(BuildContext context) => showAppSheet(context, builder: (_) => const QuickCreateSheet());

/// Lets the user choose a folder from the full tree.
///
/// Returns `(id: null)` for "No collection" / "Top level", or null if dismissed.
/// [excluding] hides folders (and their sub-folders) that can't be chosen, e.g. a folder
/// being moved. [allowArchive] offers the built-in Archive (notes only).
Future<({String? id})?> pickCollection(
  BuildContext context, {
  String? current,
  String title = 'Move to',
  String noneLabel = 'No collection',
  Set<String> excluding = const {},
  bool allowArchive = false,
}) {
  return showAppSheet<({String? id})>(
    context,
    expand: true,
    builder: (ctx) => _FolderPicker(
      current: current,
      title: title,
      noneLabel: noneLabel,
      excluding: excluding,
      allowArchive: allowArchive,
    ),
  );
}

class _FolderPicker extends StatefulWidget {
  const _FolderPicker({
    required this.current,
    required this.title,
    required this.noneLabel,
    required this.excluding,
    required this.allowArchive,
  });

  final String? current;
  final String title;
  final String noneLabel;
  final Set<String> excluding;
  final bool allowArchive;

  @override
  State<_FolderPicker> createState() => _FolderPickerState();
}

class _FolderPickerState extends State<_FolderPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final store = context.watch<WorkspaceStore>();
    final c = context.colors;
    final q = _query.trim().toLowerCase();

    final rows = <(Collection?, int)>[];
    void walk(String? parent, int depth) {
      for (final col in store.childrenOf(parent)) {
        if (widget.excluding.contains(col.id)) continue;
        if (col.isArchive && !widget.allowArchive) continue;
        if (q.isEmpty || col.name.toLowerCase().contains(q)) rows.add((col, q.isEmpty ? depth : 0));
        walk(col.id, depth + 1);
      }
    }

    walk(null, 0);

    Widget row(Collection? col, int depth) {
      final id = col?.id;
      final selected = id == widget.current;
      return Semantics(
        selected: selected,
        button: true,
        label: col == null ? widget.noneLabel : (q.isEmpty ? col.name : store.pathLabel(col.id)),
        excludeSemantics: true,
        child: InkWell(
          highlightColor: c.fill,
          onTap: () => Navigator.pop(context, (id: id)),
          child: Padding(
            padding: EdgeInsets.fromLTRB(AppSpace.page + depth * 22.0, 10, AppSpace.page, 10),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: col == null ? c.fill : collectionColor(context, col.colorIndex).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: col == null
                      ? Icon(CupertinoIcons.tray, size: 16, color: c.inkSecondary)
                      : Text(col.emoji, style: const TextStyle(fontSize: 16), textScaler: TextScaler.noScaling),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(col?.name ?? widget.noneLabel, style: AppType.body.copyWith(color: c.ink, height: 1.2)),
                      if (col != null && q.isNotEmpty && col.parentId != null)
                        Text(store.pathLabel(col.parentId), style: AppType.caption.copyWith(color: c.inkTertiary)),
                    ],
                  ),
                ),
                if (selected) Icon(CupertinoIcons.checkmark_alt, color: c.accent),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(widget.title, style: AppType.title2.copyWith(color: c.ink)),
              ),
              CupertinoButton(
                onPressed: () async {
                  final created = await createCollection(context);
                  if (created != null && context.mounted) Navigator.pop(context, (id: created.id));
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(CupertinoIcons.folder_badge_plus, size: 18, color: c.accent),
                    const SizedBox(width: 4),
                    Text('New', style: AppType.body.copyWith(color: c.accent)),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 8),
          child: CupertinoSearchTextField(
            placeholder: 'Search folders',
            backgroundColor: c.fill,
            style: AppType.body.copyWith(color: c.ink),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Expanded(
          child: Material(
            type: MaterialType.transparency,
            child: ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [if (q.isEmpty) row(null, 0), for (final (col, depth) in rows) row(col, depth)],
            ),
          ),
        ),
      ],
    );
  }
}

/// Opens a link from a Home Screen widget, Siri or Shortcuts.
Future<void> openAppLink(AppLink link) async {
  final ctx = rootNavigatorKey.currentContext;
  if (ctx == null) return;
  final store = ctx.read<WorkspaceStore>();
  void showTab(AppTab tab) {
    popToShell(ctx);
    activeTabController?.index = tab.index;
  }

  switch (link.kind) {
    case AppLinkKind.newNote:
      await createAndOpenNote(ctx);
    case AppLinkKind.newTask:
      showTab(AppTab.tasks);
      await createTask(ctx);
    case AppLinkKind.note:
      final n = store.note(link.argument!);
      if (n == null || n.isTrashed) {
        showAppSnackBar(ctx, 'That note isn\'t available any more');
      } else {
        await openNote(ctx, n);
      }
    case AppLinkKind.task:
      final t = store.task(link.argument!);
      showTab(AppTab.tasks);
      if (t != null) await openTask(ctx, t);
    case AppLinkKind.search:
      await openSearch(ctx, query: link.argument ?? '');
    case AppLinkKind.tasks:
      showTab(AppTab.tasks);
    case AppLinkKind.notes:
      showTab(AppTab.notes);
  }
}
