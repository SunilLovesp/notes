import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/haptics.dart';
import '../../editor/block.dart';
import '../../editor/block_widgets.dart';
import '../../editor/document_controller.dart';
import '../../editor/editor_toolbar.dart';
import '../../models/models.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/emoji_picker.dart';
import '../../navigation.dart';
import '../tasks/linked_tasks.dart';
import '../tags/tag_widgets.dart';
import '../templates/templates_screen.dart';
import '../../security/note_lock.dart';
import '../../core/log.dart';
import '../../premium/paywall.dart';
import '../../services/native_bridge.dart';
import '../../services/note_export.dart';
import '../../premium/plus.dart';
import '../../state/version_history.dart';
import 'version_history_screen.dart';
import '../../state/settings_store.dart';
import 'note_actions.dart';
import 'note_reminder_sheet.dart';

/// Full-screen block editor for one note.
///
/// Every edit is written into the note immediately and saved by the store within a fraction
/// of a second; leaving the screen and backgrounding the app both force an immediate save.
class NoteEditorScreen extends StatefulWidget {
  const NoteEditorScreen({super.key, required this.noteId, this.isNew = false});

  final String noteId;
  final bool isNew;

  @override
  State<NoteEditorScreen> createState() => _NoteEditorScreenState();
}

class _NoteEditorScreenState extends State<NoteEditorScreen> {
  late final WorkspaceStore _store;
  late final Note _note;
  late final DocumentController _doc;
  late final TextEditingController _title;
  late final ScrollController _scroll;
  final _titleFocus = FocusNode();
  late final AppLifecycleListener _lifecycle;
  bool _preview = false;

  bool get _readOnly => _preview || _note.isTrashed;

  @override
  void initState() {
    super.initState();
    _store = context.read<WorkspaceStore>();
    _note = _store.note(widget.noteId)!;
    _doc = DocumentController(_note.blocks, onChanged: _contentChanged)
      ..markdownShortcuts = context.read<SettingsStore>().markdownShortcuts;
    _store.openNoteIds.add(_note.id);
    // A locked note closes when the app goes to the background, so it's re-encrypted.
    _lifecycle = AppLifecycleListener(
      onHide: () {
        if (_note.locked && mounted) Navigator.of(context).maybePop();
      },
    );
    _title = TextEditingController(text: _note.title);
    // The note as it was before this editing session.
    _store.history.record(_note);
    _scroll = ScrollController(initialScrollOffset: widget.isNew ? 0 : _note.scrollOffset);
    if (widget.isNew) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _titleFocus.requestFocus());
    }
  }

  @override
  void dispose() {
    _saveScroll();
    _lifecycle.dispose();
    _store.openNoteIds.remove(_note.id);
    _title.dispose();
    _titleFocus.dispose();
    _scroll.dispose();
    _doc.dispose();
    super.dispose();
  }

  void _saveScroll() {
    if (_scroll.hasClients) _store.setScrollOffset(_note, _scroll.offset);
  }

  void _contentChanged() {
    _store.noteContentChanged(_note);
    _store.history.record(_note, periodic: true);
  }

  void _onPopped() {
    _store.history.record(_note);
    _saveScroll();
    _store.openNoteIds.remove(_note.id);
    if (_note.locked) _store.sealNote(_note);
    _store.flush();
    // Deferred so we don't notify listeners while the route is being torn down.
    Future.microtask(() => _store.discardIfEmpty(_note));
  }

  void _titleSubmitted() {
    final first = _doc.blocks.firstOrNull;
    if (first != null && first.type.isText) {
      _doc.focus(first.id, offset: 0);
    } else {
      final p = Block.text(BlockType.paragraph);
      _doc.blocks.insert(0, p);
      _doc.focus(p.id);
    }
  }

  void _togglePreview() {
    Haptics.selection();
    FocusManager.instance.primaryFocus?.unfocus();
    _doc.select(null);
    setState(() => _preview = !_preview);
  }

  Future<void> _pickEmoji() async {
    final result = await pickEmoji(context, allowRemove: _note.emoji != null);
    if (result == null) return;
    result.isEmpty ? _store.updateNote(_note, clearEmoji: true) : _store.updateNote(_note, emoji: result);
    setState(() {});
  }

  /// Leaves the editor, then runs [action] against the screen underneath (so its Undo toast shows there).
  void _closeThen(void Function(BuildContext ctx) action) {
    final nav = Navigator.of(context)..pop();
    final navContext = nav.context;
    Future.microtask(() {
      if (navContext.mounted) action(navContext);
    });
  }

  Future<void> _more() async {
    final note = _note;
    final items = <(String, VoidCallback, bool)>[
      if (note.isTrashed) ...[
        ('Restore', () => setState(() => _store.restoreNotes([note])), false),
        (
          'Delete Forever',
          () async {
            if (await confirmPermanentDelete(context, 1) && mounted) {
              _closeThen((_) => _store.deleteNotesPermanently([note]));
            }
          },
          true,
        ),
      ] else ...[
        if (_doc.canUndo) ('Undo', _doc.undo, false),
        if (_doc.canRedo) ('Redo', _doc.redo, false),
        ('Tags…', _editTags, false),
        if (note.locked) ('Remove Lock', _removeLock, false) else ('Lock Note', _lockNote, false),
        (note.reminder == null ? 'Remind me…' : 'Edit reminder…', () => showNoteReminderSheet(context, note), false),
        ('Add task for this note', () => createTask(context, linkNoteId: note.id), false),
        if (_store.tasksLinkedTo(note.id).isNotEmpty) ('Linked tasks', () => showLinkedTasks(context, note), false),
        ('Word count and info', _showInfo, false),
        if (!note.locked) ('Version history', _openHistory, false),
        if (!note.locked) ('Share…', () => shareNote(context, note), false),
        if (!note.locked) ('Export as PDF…', _exportPdf, false),
        ('Copy as text', _copyAll, false),
        if (!note.locked) ('Save as template', () => showTemplateDetailsSheet(context, note: note), false),
        ('Move to…', () => moveNotesWithPicker(context, [note]), false),
        (note.emoji == null ? 'Add icon' : 'Change icon', _pickEmoji, false),
        ('Duplicate', () => duplicateNotesWithToast(context, [note]), false),
        if (note.archived)
          ('Unarchive', () => archiveNotesWithUndo(context, [note], archive: false), false)
        else
          ('Archive', () => _closeThen((ctx) => archiveNotesWithUndo(ctx, [note])), false),
        ('Delete', () => _closeThen((ctx) => trashNotesWithUndo(ctx, [note])), true),
      ],
    ];
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        actions: [
          for (final (label, run, destructive) in items)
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

  Future<void> _exportPdf() async {
    if (!await requirePlus(context, PlusFeature.export) || !mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _store.flush();
    try {
      final path = await exportNotePdf(_store, _note);
      final shown = await NativeBridge.share(paths: [path]);
      if (!shown && mounted) showAppSnackBar(context, 'PDF saved to $path');
    } catch (e) {
      logError('PDF export failed', e);
      if (mounted) showAppSnackBar(context, 'Couldn\'t create the PDF');
    }
  }

  Future<void> _openHistory() async {
    if (!await requirePlus(context, PlusFeature.versionHistory) || !mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    // Make sure the latest edits are in the list.
    _store.history.record(_note);
    await Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => VersionHistoryScreen(note: _note, onAction: _applyVersion),
      ),
    );
  }

  void _applyVersion(NoteVersion v, VersionAction action) {
    switch (action) {
      case VersionAction.restore:
        // Keep what's there now as a version too, so restoring can itself be undone.
        _store.history.record(_note);
        _doc.replaceAll(v.blocks);
        _title.text = v.title;
        _store.updateNote(_note, title: v.title);
        Haptics.medium();
        showAppSnackBar(context, 'Restored version from ${Fmt.dayAndTime(v.at)}');
      case VersionAction.restoreAsCopy:
        final copy = _store.restoreVersionAsCopy(_note, v);
        Haptics.medium();
        showAppSnackBar(context, 'Saved as “${copy.displayTitle}”');
    }
  }

  Future<void> _lockNote() async {
    final err = await context.read<NoteLockService>().lock(_store, _note, keepOpen: true);
    if (!mounted) return;
    if (err != null) {
      if (err.isNotEmpty) showAppSnackBar(context, err);
      return;
    }
    setState(() {});
    showAppSnackBar(context, 'Note locked. It will need Face ID or your passcode to open.');
  }

  Future<void> _removeLock() async {
    final err = await context.read<NoteLockService>().removeLock(_store, _note);
    if (!mounted) return;
    if (err != null && err.isNotEmpty) return showAppSnackBar(context, err);
    if (err == null) {
      setState(() {});
      showAppSnackBar(context, 'Lock removed');
    }
  }

  void _editTags() => showTagPicker(
    context,
    title: 'Tags',
    selected: _note.tagIds.toSet(),
    onChanged: (ids) => _store.setNoteTags(_note, ids.toList()),
  );

  void _copyAll() {
    final text = [
      if (_note.title.trim().isNotEmpty) '# ${_note.title.trim()}',
      blocksToMarkdown(_doc.blocks),
    ].join('\n\n');
    Clipboard.setData(ClipboardData(text: text));
    Haptics.light();
    showAppSnackBar(context, 'Note copied as text');
  }

  void _showInfo() {
    final words = _doc.wordCount;
    final minutes = (words / 230).ceil();
    final rows = [
      ('Words', '$words'),
      ('Characters', '${_doc.characterCount}'),
      ('Characters (no spaces)', '${_doc.characterCountNoSpaces}'),
      ('Blocks', '${_doc.blocks.length}'),
      ('Reading time', words == 0 ? '—' : '$minutes min'),
      ('Created', Fmt.dayAndTime(_note.createdAt)),
      ('Last edited', Fmt.dayAndTime(_note.updatedAt)),
    ];
    showAppSheet<void>(
      context,
      builder: (ctx) {
        final c = ctx.colors;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Info', style: AppType.title2.copyWith(color: c.ink)),
                const SizedBox(height: 12),
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (final (i, (k, v)) in rows.indexed) ...[
                        if (i > 0)
                          Padding(
                            padding: const EdgeInsets.only(left: 16),
                            child: Divider(color: c.separator),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(k, style: AppType.body.copyWith(color: c.ink)),
                              ),
                              Text(v, style: AppType.body.copyWith(color: c.inkSecondary)),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Rebuild the chrome (pin/star/collection) when the store changes, not the blocks.
    context.select<WorkspaceStore, Object>(
      (s) => Object.hash(
        _note.pinned,
        _note.favorite,
        _note.archived,
        _note.deletedAt,
        _note.collectionId,
        _note.emoji,
        _note.reminder,
        _note.reminderRepeat,
        Object.hashAll(s.tagsOf(_note).map((t) => Object.hash(t.name, t.colorIndex))),
        s.tasksLinkedTo(_note.id).length,
      ),
    );
    final note = _note;
    final settings = context.watch<SettingsStore>();
    _doc.markdownShortcuts = settings.markdownShortcuts;
    final col = _store.collection(note.collectionId);

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _onPopped();
      },
      child: Scaffold(
        backgroundColor: c.card,
        resizeToAvoidBottomInset: true,
        appBar: CupertinoNavigationBar(
          backgroundColor: c.card.withValues(alpha: 0.92),
          border: null,
          previousPageTitle: 'Back',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!note.isTrashed) ...[
                _BarIcon(
                  icon: _preview ? CupertinoIcons.pencil : CupertinoIcons.eye,
                  label: _preview ? 'Edit' : 'Preview',
                  onTap: _togglePreview,
                ),
                _BarIcon(
                  icon: note.favorite ? CupertinoIcons.star_fill : CupertinoIcons.star,
                  color: note.favorite ? c.sand : null,
                  label: note.favorite ? 'Remove from favorites' : 'Add to favorites',
                  onTap: () {
                    Haptics.selection();
                    _store.toggleFavorite(note);
                  },
                ),
                _BarIcon(
                  icon: note.pinned ? CupertinoIcons.pin_fill : CupertinoIcons.pin,
                  label: note.pinned ? 'Unpin' : 'Pin',
                  onTap: () {
                    Haptics.selection();
                    _store.togglePin(note);
                  },
                ),
              ],
              _BarIcon(icon: CupertinoIcons.ellipsis_circle, label: 'More', onTap: _more),
            ],
          ),
        ),
        body: EditorPrefs(
          fontFamily: settings.effectiveFont(context.watch<PlusStore>().isPlus).family,
          scale: settings.editorSize.scale,
          lineHeight: settings.lineSpacing.height,
          spellCheck: settings.spellCheck,
          smartPunctuation: settings.smartPunctuation,
          child: Column(
            children: [
              Expanded(
                child: NotificationListener<ScrollEndNotification>(
                  onNotification: (_) {
                    _saveScroll();
                    return false;
                  },
                  child: _maybeSelectable(
                    CustomScrollView(
                      controller: _scroll,
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
                      slivers: [
                        SliverToBoxAdapter(child: _header(context, note, col)),
                        BlockListSliver(doc: _doc, readOnly: _readOnly),
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            // Tapping below the last block continues writing at the end.
                            onTap: _readOnly ? null : _doc.appendParagraphAndFocus,
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 160),
                              alignment: Alignment.bottomLeft,
                              padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                              child: !context.watch<SettingsStore>().showWordCount
                                  ? const SizedBox.shrink()
                                  : ValueListenableBuilder(
                                      valueListenable: _doc.textVersion,
                                      builder: (_, _, _) {
                                        final w = _doc.wordCount;
                                        return Text(
                                          '$w ${w == 1 ? 'word' : 'words'} · ${_doc.characterCount} characters',
                                          style: AppType.caption.copyWith(color: c.inkTertiary),
                                        );
                                      },
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (!_readOnly) EditorToolbar(doc: _doc),
            ],
          ),
        ),
      ),
    );
  }

  /// In preview mode text can be selected across blocks for copying.
  Widget _maybeSelectable(Widget child) => _readOnly ? SelectionArea(child: child) : child;

  Widget _header(BuildContext context, Note note, Collection? col) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (note.isTrashed)
            _StatusBanner(
              icon: CupertinoIcons.trash,
              message: 'In Recently Deleted. Restore this note to edit it.',
              actionLabel: 'Restore',
              onAction: () {
                Haptics.medium();
                setState(() => _store.restoreNotes([note]));
              },
            )
          else if (note.archived)
            _StatusBanner(
              icon: CupertinoIcons.archivebox,
              message: 'This note is archived.',
              actionLabel: 'Unarchive',
              onAction: () {
                Haptics.medium();
                _store.setArchived([note], false);
              },
            )
          else if (_preview)
            _StatusBanner(
              icon: CupertinoIcons.eye,
              message: 'Preview. Links open when tapped.',
              actionLabel: 'Edit',
              onAction: _togglePreview,
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: Pressable(
              onTap: _readOnly ? null : _pickEmoji,
              semanticLabel: note.emoji == null ? 'Add icon' : 'Change icon',
              child: note.emoji == null
                  ? (_readOnly
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(CupertinoIcons.smiley, size: 16, color: c.inkTertiary),
                                const SizedBox(width: 6),
                                Text('Add icon', style: AppType.footnote.copyWith(color: c.inkTertiary)),
                              ],
                            ),
                          ))
                  : Text(note.emoji!, style: const TextStyle(fontSize: 48)),
            ),
          ),
          const SizedBox(height: 8),
          _readOnly
              ? Text(note.displayTitle, style: AppType.title1.copyWith(color: c.ink))
              : TextField(
                  controller: _title,
                  focusNode: _titleFocus,
                  maxLines: null,
                  textInputAction: TextInputAction.next,
                  textCapitalization: TextCapitalization.sentences,
                  style: AppType.title1.copyWith(color: c.ink),
                  decoration: InputDecoration(
                    hintText: 'Untitled',
                    hintStyle: AppType.title1.copyWith(color: c.inkTertiary.withValues(alpha: 0.6)),
                    isCollapsed: true,
                  ),
                  onChanged: (v) {
                    _store.updateNote(note, title: v.replaceAll('\n', ' '));
                    _store.history.record(note, periodic: true);
                  },
                  onSubmitted: (_) => _titleSubmitted(),
                ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!_readOnly || col != null)
                Pressable(
                  onTap: _readOnly ? null : () => moveNotesWithPicker(context, [note]),
                  semanticLabel: col == null ? 'Add to collection' : 'Collection ${col.name}. Change',
                  child: MetaChip(
                    label: col == null ? 'Add to collection' : '${col.emoji} ${col.name}',
                    icon: col == null ? CupertinoIcons.folder_badge_plus : null,
                  ),
                ),
              Text('Edited ${Fmt.ago(note.updatedAt)}', style: AppType.caption.copyWith(color: c.inkTertiary)),
              if (_store.tasksLinkedTo(note.id).isNotEmpty)
                Pressable(
                  onTap: () => showLinkedTasks(context, note),
                  semanticLabel: 'Linked tasks',
                  child: MetaChip(
                    label: () {
                      final linked = _store.tasksLinkedTo(note.id);
                      final open = linked.where((t) => !t.done).length;
                      return '${linked.length} ${linked.length == 1 ? 'task' : 'tasks'}${open < linked.length ? ' · $open open' : ''}';
                    }(),
                    icon: CupertinoIcons.checkmark_square,
                    color: c.accent,
                  ),
                ),
              if (note.reminder != null)
                Pressable(
                  onTap: _readOnly ? null : () => showNoteReminderSheet(context, note),
                  semanticLabel: 'Reminder ${Fmt.dayAndTime(note.reminder!)}. Change',
                  child: MetaChip(
                    label: note.reminderRepeat == RepeatRule.none
                        ? Fmt.dayAndTime(note.reminder!)
                        : '${Fmt.time(note.reminder!)} · ${note.reminderRepeat.label.toLowerCase()}',
                    icon: note.reminderRepeat == RepeatRule.none ? CupertinoIcons.bell : CupertinoIcons.repeat,
                    color: c.blue,
                  ),
                ),
            ],
          ),
          if (_store.tagsOf(note).isNotEmpty || !_readOnly) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final t in _store.tagsOf(note))
                  TagChip(
                    tag: t,
                    small: true,
                    onTap: () => openSearch(context, query: 'tag:${t.name.contains(' ') ? '"${t.name}"' : t.name} '),
                  ),
                if (!_readOnly)
                  Pressable(
                    semanticLabel: _store.tagsOf(note).isEmpty ? 'Add tags' : 'Edit tags',
                    onTap: _editTags,
                    child: MetaChip(label: _store.tagsOf(note).isEmpty ? 'Add tag' : 'Edit', icon: CupertinoIcons.tag),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Divider(color: c.separator),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}

class _BarIcon extends StatelessWidget {
  const _BarIcon({required this.icon, required this.label, required this.onTap, this.color});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      button: true,
      excludeSemantics: true,
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        minimumSize: const Size(38, 44),
        onPressed: onTap,
        child: Icon(icon, size: 22, color: color ?? context.colors.accent),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.icon, required this.message, required this.actionLabel, required this.onAction});

  final IconData icon;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
          decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(AppRadius.tile)),
          child: Row(
            children: [
              Icon(icon, size: 18, color: c.inkSecondary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(message, style: AppType.footnote.copyWith(color: c.inkSecondary)),
              ),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                minimumSize: const Size(44, 36),
                onPressed: onAction,
                child: Text(
                  actionLabel,
                  style: AppType.subhead.copyWith(color: c.accent, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
