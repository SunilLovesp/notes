import 'package:flutter/material.dart';

import 'block.dart';
import 'block_text_controller.dart';
import 'rich_text.dart';

/// An open slash-command menu: the "/" is at [start] in block [blockId].
class SlashState {
  SlashState(this.blockId, this.start);
  final String blockId;
  final int start;
  String query = '';
}

class _Snapshot {
  _Snapshot(this.blocks, this.focusId, this.selection);
  final List<Block> blocks;
  final String? focusId;
  final TextSelection? selection;
}

/// Owns the block list of one note while it is being edited: structure, focus, the slash
/// menu and undo/redo. Text lives in per-block [BlockTextController]s and is copied into the
/// blocks on every change, so [blocks] is always the up-to-date document.
class DocumentController extends ChangeNotifier implements BlockTextHost {
  DocumentController(this.blocks, {required this.onChanged}) {
    if (blocks.isEmpty) blocks.add(Block.text(BlockType.paragraph));
  }

  /// The note's block list (shared with the note and mutated in place).
  final List<Block> blocks;

  /// Called after every content change so the note can be saved.
  final VoidCallback onChanged;

  /// Whether "# ", "- ", "[] " etc. at the start of a line convert the block.
  bool markdownShortcuts = true;

  /// Bumped on every text change (for word counts) without rebuilding the block list.
  final textVersion = ValueNotifier(0);

  /// Bumped when undo/redo availability may have changed (cheap to listen to while typing).
  final history = ValueNotifier(0);

  final _controllers = <String, BlockTextController>{};
  final _focusNodes = <String, FocusNode>{};

  String? focusedId;
  String? selectedId;
  String? _lastFocusedId;
  TextSelection? _lastSelection;
  SlashState? slash;

  static const _maxHistory = 200;
  static const _groupWindow = Duration(milliseconds: 1200);
  final _undo = <_Snapshot>[];
  final _redo = <_Snapshot>[];
  String? _group;
  DateTime _groupAt = DateTime(0);

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  // ---------------------------------------------------------------------------
  // Lookup
  // ---------------------------------------------------------------------------

  Block? byId(String? id) => id == null ? null : blocks.where((b) => b.id == id).firstOrNull;
  int indexOfId(String id) => blocks.indexWhere((b) => b.id == id);
  Block? get focusedBlock => byId(focusedId);

  /// The block most recently edited, even if the keyboard is currently hidden.
  Block? get activeBlock => byId(focusedId ?? selectedId ?? _lastFocusedId);

  BlockTextController controllerFor(Block b) {
    final c = _controllers.putIfAbsent(
      b.id,
      () => BlockTextController(blockId: b.id, content: b.text, host: this, rich: b.type.isRich),
    );
    c.rich = b.type.isRich;
    return c;
  }

  BlockTextController? controllerOf(String? id) => id == null ? null : _controllers[id];

  FocusNode focusNodeFor(Block b) => _focusNodes.putIfAbsent(b.id, () {
    final node = FocusNode(debugLabel: 'block ${b.id}');
    node.addListener(() => _onFocusChange(b.id, node));
    return node;
  });

  void _onFocusChange(String id, FocusNode node) {
    if (node.hasFocus) {
      focusedId = id;
      selectedId = null;
      _lastFocusedId = id;
    } else if (focusedId == id) {
      focusedId = null;
      _lastSelection = _controllers[id]?.contentSelection;
      if (slash?.blockId == id) slash = null;
    }
    notifyListeners();
  }

  /// Blocks shown on screen: children of collapsed toggles are hidden.
  List<Block> get visibleBlocks {
    final out = <Block>[];
    int? hideDeeperThan;
    for (final b in blocks) {
      if (hideDeeperThan != null) {
        if (b.indent > hideDeeperThan) continue;
        hideDeeperThan = null;
      }
      out.add(b);
      if (b.type == BlockType.toggle && b.collapsed) hideDeeperThan = b.indent;
    }
    return out;
  }

  /// Index one past the last descendant of the block at [index].
  int subtreeEnd(int index) {
    final indent = blocks[index].indent;
    var i = index + 1;
    while (i < blocks.length && blocks[i].indent > indent) {
      i++;
    }
    return i;
  }

  bool hasChildren(Block b) {
    final i = indexOfId(b.id);
    return i >= 0 && i + 1 < blocks.length && blocks[i + 1].indent > b.indent;
  }

  Map<String, int> get numbers {
    final n = listNumbers(blocks);
    return {for (var i = 0; i < blocks.length; i++) blocks[i].id: n[i]};
  }

  // ---------------------------------------------------------------------------
  // Stats
  // ---------------------------------------------------------------------------

  String get _allText => blocks.map((b) => b.searchableText).where((t) => t.isNotEmpty).join('\n');
  int get wordCount => RegExp(r'\S+').allMatches(_allText).length;
  int get characterCount => _allText.replaceAll('\n', '').length;
  int get characterCountNoSpaces => _allText.replaceAll(RegExp(r'\s'), '').length;

  // ---------------------------------------------------------------------------
  // Change notification & history
  // ---------------------------------------------------------------------------

  void _contentChanged() {
    textVersion.value++;
    onChanged();
  }

  void _structureChanged() {
    notifyListeners();
    _contentChanged();
  }

  _Snapshot _capture({String? overrideId, RichContent? overrideText}) {
    final focus = focusedId ?? _lastFocusedId;
    return _Snapshot(
      [for (final b in blocks) b.id == overrideId && overrideText != null ? (b.copy()..text = overrideText) : b.copy()],
      focus,
      focus == null ? null : (_controllers[focus]?.contentSelection),
    );
  }

  void _push(_Snapshot s) {
    _undo.add(s);
    if (_undo.length > _maxHistory) _undo.removeAt(0);
    _redo.clear();
    history.value++;
  }

  /// Records the current state before a structural edit (each is its own undo step).
  void _checkpoint({String? overrideId, RichContent? overrideText}) {
    _push(_capture(overrideId: overrideId, overrideText: overrideText));
    _group = null;
  }

  /// Records state before an edit that may be merged with the previous one (typing).
  void _checkpointGrouped(String group, {String? overrideId, RichContent? overrideText}) {
    final now = DateTime.now();
    if (group != _group || now.difference(_groupAt) > _groupWindow) {
      _push(_capture(overrideId: overrideId, overrideText: overrideText));
    }
    _group = group;
    _groupAt = now;
  }

  void undo() {
    if (_undo.isEmpty) return;
    _redo.add(_capture());
    _restore(_undo.removeLast());
    history.value++;
  }

  void redo() {
    if (_redo.isEmpty) return;
    _undo.add(_capture());
    _restore(_redo.removeLast());
    history.value++;
  }

  /// Replaces the whole document (e.g. restoring a saved version) as one undoable step.
  void replaceAll(List<Block> next) {
    _checkpoint();
    final copies = [for (final b in next) b.copy()];
    if (copies.isEmpty) copies.add(Block.text(BlockType.paragraph));
    _restore(_Snapshot(copies, null, null));
  }

  void _restore(_Snapshot s) {
    _group = null;
    slash = null;
    blocks
      ..clear()
      ..addAll(s.blocks.map((b) => b.copy()));
    final ids = blocks.map((b) => b.id).toSet();
    for (final b in blocks) {
      final c = _controllers[b.id];
      if (c == null) continue;
      c.rich = b.type.isRich;
      if (c.content != b.text) {
        c.setContent(b.text, selection: b.id == s.focusId ? s.selection : null);
      }
    }
    _disposeMissing(ids);
    if (s.focusId != null && byId(s.focusId) != null && byId(s.focusId)!.type.isText) {
      focus(s.focusId!, selection: s.selection);
    }
    _structureChanged();
  }

  void _disposeMissing(Set<String> keep) {
    final goneControllers = _controllers.keys.where((id) => !keep.contains(id)).toList();
    final goneNodes = _focusNodes.keys.where((id) => !keep.contains(id)).toList();
    final cs = [for (final id in goneControllers) _controllers.remove(id)!];
    final ns = [for (final id in goneNodes) _focusNodes.remove(id)!];
    // Dispose after the frame so widgets still holding them can unmount first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in cs) {
        c.dispose();
      }
      for (final n in ns) {
        n.dispose();
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Focus
  // ---------------------------------------------------------------------------

  ({String id, TextSelection selection})? _pendingFocus;

  /// Focuses a text block and places the caret. Works for blocks created in this frame.
  void focus(String id, {int? offset, TextSelection? selection}) {
    final b = byId(id);
    if (b == null || !b.type.isText) return;
    _revealBlock(b);
    selectedId = null;
    _pendingFocus = (id: id, selection: selection ?? TextSelection.collapsed(offset: offset ?? b.text.length));
    notifyListeners();
    _applyPendingFocus(3);
  }

  void _applyPendingFocus(int retries) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final p = _pendingFocus;
      if (p == null) return;
      final node = _focusNodes[p.id];
      final c = _controllers[p.id];
      if (node == null || c == null || node.context == null) {
        if (retries > 0) _applyPendingFocus(retries - 1);
        return;
      }
      _pendingFocus = null;
      node.requestFocus();
      final len = c.plain.length;
      final sel = p.selection;
      c.contentSelection = TextSelection(
        baseOffset: sel.baseOffset.clamp(0, len),
        extentOffset: sel.extentOffset.clamp(0, len),
      );
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Re-focuses the last edited block (e.g. after a sheet closed).
  void restoreFocus() {
    final id = _lastFocusedId;
    if (id != null && byId(id) != null) focus(id, selection: _lastSelection);
  }

  /// Selects a non-text block (image, divider…), showing its handle and outline.
  void select(String? id) {
    FocusManager.instance.primaryFocus?.unfocus();
    selectedId = id;
    notifyListeners();
  }

  void _revealBlock(Block b) {
    var i = indexOfId(b.id);
    var indent = b.indent;
    while (i > 0 && indent > 0) {
      i--;
      final p = blocks[i];
      if (p.indent < indent) {
        if (p.type == BlockType.toggle && p.collapsed) p.collapsed = false;
        indent = p.indent;
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Block operations
  // ---------------------------------------------------------------------------

  static Block newBlock(BlockType type) => switch (type) {
    BlockType.table => Block.table(),
    BlockType.callout => Block(type: type, emoji: '💡'),
    BlockType.date => Block(type: type, date: DateTime.now()),
    _ => Block(type: type),
  };

  /// Inserts [block] after [afterId] (or at the end). Non-text blocks get an empty paragraph
  /// after them so writing can continue.
  void insert(Block block, {String? afterId, bool focusIt = true}) {
    _checkpoint();
    _insertRaw(block, afterId: afterId);
    if (block.type.isText) {
      if (focusIt) focus(block.id, offset: block.text.length);
    } else {
      _ensureParagraphAfter(block, focusIt: focusIt);
    }
    _structureChanged();
  }

  void _insertRaw(Block block, {String? afterId}) {
    final after = byId(afterId);
    if (after == null) {
      blocks.add(block);
      return;
    }
    final i = indexOfId(after.id);
    if (after.type == BlockType.toggle && !after.collapsed) {
      // First child of an open toggle.
      block.indent = (after.indent + 1).clamp(0, Block.maxIndent);
      blocks.insert(i + 1, block);
    } else {
      block.indent = after.indent;
      blocks.insert(subtreeEnd(i), block);
    }
  }

  void _ensureParagraphAfter(Block b, {required bool focusIt}) {
    final i = indexOfId(b.id);
    final next = i + 1 < blocks.length ? blocks[i + 1] : null;
    if (next != null && next.type == BlockType.paragraph && next.isEmpty) {
      if (focusIt) focus(next.id);
      return;
    }
    final p = Block.text(BlockType.paragraph)..indent = b.indent;
    blocks.insert(i + 1, p);
    if (focusIt) focus(p.id);
  }

  /// Replaces an empty text block in place, or inserts after it when it has content.
  void insertOrReplace(Block at, Block block) {
    if (at.type.isText && at.isEmpty && !hasChildren(at)) {
      _checkpoint();
      final i = indexOfId(at.id);
      block.indent = at.indent;
      blocks[i] = block;
      _disposeMissing(blocks.map((b) => b.id).toSet());
      if (block.type.isText) {
        focus(block.id);
      } else {
        _ensureParagraphAfter(block, focusIt: true);
      }
      _structureChanged();
    } else {
      insert(block, afterId: at.id);
    }
  }

  /// "Turn into": changes a text block's type, keeping its text.
  void convert(Block b, BlockType type) {
    if (!b.type.isText || !type.isText || b.type == type) return;
    _checkpoint();
    final c = _controllers[b.id];
    final sel = c?.contentSelection;
    b.type = type;
    if (!type.isRich) b.text = RichContent.plain(b.text.text);
    if (type == BlockType.callout) b.emoji ??= '💡';
    if (type != BlockType.todo) b.checked = false;
    if (c != null) {
      c.rich = type.isRich;
      c.setContent(b.text, selection: sel);
    }
    _structureChanged();
  }

  void delete(Block b) {
    final i = indexOfId(b.id);
    if (i < 0) return;
    _checkpoint();
    // A collapsed toggle takes its hidden children with it.
    final end = b.type == BlockType.toggle && b.collapsed ? subtreeEnd(i) : i + 1;
    blocks.removeRange(i, end);
    if (blocks.isEmpty) blocks.add(Block.text(BlockType.paragraph));
    if (slash?.blockId == b.id) slash = null;
    if (selectedId == b.id) selectedId = null;
    _disposeMissing(blocks.map((e) => e.id).toSet());
    final prev = blocks
        .sublist(0, i.clamp(0, blocks.length))
        .lastWhere((e) => e.type.isText, orElse: () => blocks.first);
    if (focusedId == b.id || focusedId == null) focus(prev.id);
    _structureChanged();
  }

  void duplicate(Block b) {
    final i = indexOfId(b.id);
    if (i < 0) return;
    _checkpoint();
    final end = subtreeEnd(i);
    final copies = [for (final x in blocks.sublist(i, end)) x.copy(newIdentity: true)];
    blocks.insertAll(end, copies);
    _structureChanged();
  }

  /// Moves a block (with its children) from one visible position to another.
  /// [to] is the destination index in the visible list after removal.
  void moveVisible(int from, int to) {
    final vis = visibleBlocks;
    if (from < 0 || from >= vis.length) return;
    final moving = vis[from];
    final start = indexOfId(moving.id);
    final end = subtreeEnd(start);
    final chunk = blocks.sublist(start, end);
    final remaining = vis.where((b) => !chunk.contains(b)).toList();
    final target = to.clamp(0, remaining.length);
    if (target == from) return; // dropped where it started
    _checkpoint();
    blocks.removeRange(start, end);
    final insertAt = target < remaining.length ? indexOfId(remaining[target].id) : blocks.length;
    // Keep the outline valid: a block can be at most one level deeper than the one above it.
    final maxIndent = insertAt == 0 ? 0 : blocks[insertAt - 1].indent + 1;
    final delta = moving.indent.clamp(0, maxIndent) - moving.indent;
    for (final b in chunk) {
      b.indent = (b.indent + delta).clamp(0, Block.maxIndent);
    }
    blocks.insertAll(insertAt, chunk);
    _structureChanged();
  }

  void moveUp(Block b) {
    final vis = visibleBlocks;
    final i = vis.indexOf(b);
    if (i > 0) moveVisible(i, i - 1);
  }

  void moveDown(Block b) {
    final vis = visibleBlocks;
    final i = vis.indexOf(b);
    if (i < 0) return;
    final start = indexOfId(b.id);
    final afterSubtree = subtreeEnd(start);
    if (afterSubtree >= blocks.length) return;
    // Jump past the next sibling's whole subtree.
    final nextVisIndex = vis.indexOf(blocks[afterSubtree]);
    final chunkVisible = vis.where((x) {
      final xi = indexOfId(x.id);
      return xi >= start && xi < afterSubtree;
    }).length;
    final nextEnd = subtreeEnd(afterSubtree);
    final nextVisibleCount = vis.where((x) {
      final xi = indexOfId(x.id);
      return xi >= afterSubtree && xi < nextEnd;
    }).length;
    moveVisible(i, nextVisIndex - chunkVisible + nextVisibleCount);
  }

  bool canIndent(Block b) {
    final i = indexOfId(b.id);
    return i > 0 && b.indent < Block.maxIndent && b.indent <= blocks[i - 1].indent;
  }

  void indent(Block b) {
    if (!canIndent(b)) return;
    _shiftSubtree(b, 1);
  }

  void outdent(Block b) {
    if (b.indent == 0) return;
    _shiftSubtree(b, -1);
  }

  void _shiftSubtree(Block b, int delta) {
    _checkpoint();
    final i = indexOfId(b.id);
    for (final x in blocks.sublist(i, subtreeEnd(i))) {
      x.indent = (x.indent + delta).clamp(0, Block.maxIndent);
    }
    _structureChanged();
  }

  void toggleChecked(Block b) {
    _checkpoint();
    b.checked = !b.checked;
    _structureChanged();
  }

  void toggleCollapsed(Block b) {
    b.collapsed = !b.collapsed;
    if (b.collapsed && focusedId != null) {
      // Don't leave the caret inside a hidden child.
      final i = indexOfId(b.id);
      final hidden = blocks.sublist(i + 1, subtreeEnd(i)).any((x) => x.id == focusedId);
      if (hidden) focus(b.id);
    }
    _structureChanged();
  }

  /// Applies a change to a block's non-text fields (date, url, caption, table…).
  /// Edits sharing a [group] within a short window undo together (e.g. typing in a cell).
  void update(Block b, void Function(Block b) change, {String? group}) {
    group == null ? _checkpoint() : _checkpointGrouped(group);
    change(b);
    if (group == null) {
      _structureChanged();
    } else {
      _contentChanged();
    }
  }

  /// Adds an empty paragraph at the end (tapping below the last block).
  void appendParagraphAndFocus() {
    final last = blocks.isEmpty ? null : blocks.last;
    if (last != null && last.type == BlockType.paragraph && last.isEmpty && last.indent == 0) {
      focus(last.id);
      return;
    }
    insert(Block.text(BlockType.paragraph));
  }

  // ---------------------------------------------------------------------------
  // Slash menu
  // ---------------------------------------------------------------------------

  List<BlockType> get slashResults =>
      slash == null ? const [] : BlockType.values.where((t) => t.matches(slash!.query)).toList();

  void closeSlash() {
    if (slash == null) return;
    slash = null;
    notifyListeners();
  }

  /// Removes the typed "/query" and returns the block it was in.
  Block? consumeSlash() {
    final s = slash;
    if (s == null) return null;
    slash = null;
    final b = byId(s.blockId);
    final c = _controllers[s.blockId];
    if (b == null || c == null) return null;
    final end = (s.start + 1 + s.query.length).clamp(0, c.plain.length);
    final before = c.content;
    final next = before.slice(0, s.start) + before.slice(end);
    _checkpoint(overrideId: b.id, overrideText: before);
    c.setContent(next, selection: TextSelection.collapsed(offset: s.start));
    b.text = next;
    _structureChanged();
    return b;
  }

  void _updateSlash(BlockTextController c) {
    final s = slash;
    if (s == null || s.blockId != c.blockId) return;
    final text = c.plain;
    final caret = c.contentSelection.extentOffset;
    if (s.start >= text.length || text[s.start] != '/' || caret <= s.start) {
      slash = null;
    } else {
      final q = text.substring(s.start + 1, caret);
      if (q.length > 24 ||
          q.contains('  ') ||
          (q.isNotEmpty && BlockType.values.every((t) => !t.matches(q)) && q.contains(' '))) {
        slash = null;
      } else {
        s.query = q;
      }
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // BlockTextHost
  // ---------------------------------------------------------------------------

  @override
  bool allowsNewlines(BlockTextController c) => byId(c.blockId)?.type == BlockType.code;

  @override
  void onTextChanged(BlockTextController c, RichContent before, {required String inserted, required int at}) {
    final b = byId(c.blockId);
    if (b == null) return;
    _checkpointGrouped('text:${b.id}', overrideId: b.id, overrideText: before);
    b.text = c.content;

    if (_applyMarkdownShortcut(b, c, inserted, at)) return;

    if (inserted == '/' && b.type.isRich && (at == 0 || RegExp(r'\s').hasMatch(c.plain[at - 1]))) {
      slash = SlashState(b.id, at);
      notifyListeners();
    } else if (slash != null) {
      _updateSlash(c);
    }
    _contentChanged();
  }

  static const _shortcuts = {
    '#': BlockType.heading1,
    '##': BlockType.heading2,
    '###': BlockType.heading3,
    '-': BlockType.bulleted,
    '*': BlockType.bulleted,
    '1.': BlockType.numbered,
    '[]': BlockType.todo,
    '>': BlockType.quote,
  };

  /// Markdown-style shortcuts typed at the start of a text block ("# ", "- ", "[] ", "```").
  bool _applyMarkdownShortcut(Block b, BlockTextController c, String inserted, int at) {
    if (!markdownShortcuts || b.type != BlockType.paragraph) return false;
    BlockType? target;
    var prefixLen = 0;
    if (inserted == ' ') {
      final prefix = c.plain.substring(0, at);
      target = _shortcuts[prefix];
      prefixLen = at + 1;
    } else if (inserted == '`' && c.plain.startsWith('```') && at == 2) {
      target = BlockType.code;
      prefixLen = 3;
    }
    if (target == null) return false;
    final rest = b.text.slice(prefixLen);
    b.type = target;
    b.text = target.isRich ? rest : RichContent.plain(rest.text);
    c.rich = target.isRich;
    c.setContent(b.text, selection: const TextSelection.collapsed(offset: 0));
    _group = null;
    _structureChanged();
    return true;
  }

  @override
  void onFormatChanged(BlockTextController c, RichContent before) {
    final b = byId(c.blockId);
    if (b == null) return;
    _checkpoint(overrideId: b.id, overrideText: before);
    b.text = c.content;
    _contentChanged();
  }

  @override
  void onSelectionChanged(BlockTextController c) {
    if (slash != null) _updateSlash(c);
    if (c.blockId == focusedId) _lastSelection = c.contentSelection;
  }

  @override
  void onSplit(BlockTextController c, RichContent before, RichContent tail, {required bool pasted}) {
    final b = byId(c.blockId);
    if (b == null) return;
    _checkpoint(overrideId: b.id, overrideText: before);
    slash = null;
    final head = c.content;
    b.text = head;

    if (pasted) {
      _pasteLines(b, tail);
    } else if (head.isEmpty &&
        tail.isEmpty &&
        (b.type.isListLike || b.type == BlockType.quote || b.type == BlockType.callout)) {
      // Enter on an empty list item leaves the list (outdenting first when nested).
      if (b.indent > 0) {
        for (final x in blocks.sublist(indexOfId(b.id), subtreeEnd(indexOfId(b.id)))) {
          x.indent = (x.indent - 1).clamp(0, Block.maxIndent);
        }
      } else {
        b.type = BlockType.paragraph;
        b.checked = false;
      }
      focus(b.id, offset: 0);
    } else if (head.isEmpty && tail.isNotEmpty) {
      // Enter at the very start: push the line down by inserting an empty block above.
      b.text = tail;
      c.setContent(tail, selection: const TextSelection.collapsed(offset: 0));
      final above = Block(type: b.type.continuesOnEnter ? b.type : BlockType.paragraph, indent: b.indent);
      blocks.insert(indexOfId(b.id), above);
      focus(b.id, offset: 0);
    } else {
      final nextType = b.type.continuesOnEnter ? b.type : BlockType.paragraph;
      final next = Block(type: nextType, text: tail.isEmpty ? RichContent.empty : tail);
      _insertRaw(next, afterId: b.id);
      focus(next.id, offset: 0);
    }
    _structureChanged();
  }

  /// Multi-line paste: the first line stays in the block, the rest become blocks
  /// (Markdown prefixes like "- " and "# " are understood).
  void _pasteLines(Block b, RichContent tail) {
    final lines = tail.text.split('\n');
    final single = lines.length == 1;
    var after = b;
    for (final (i, line) in lines.indexed) {
      Block nb;
      if (single) {
        nb = Block(type: BlockType.paragraph, text: tail);
      } else {
        final parsed = parseMarkdown(line);
        nb = parsed.isEmpty ? Block.text(BlockType.paragraph) : parsed.first;
        if (i == lines.length - 1 && parsed.isEmpty && line.isEmpty) continue;
      }
      nb.indent = after.indent + nb.indent;
      blocks.insert(subtreeEnd(indexOfId(after.id)), nb);
      after = nb;
    }
    if (after.type.isText) {
      focus(after.id);
    }
  }

  @override
  void onBackspaceAtStart(BlockTextController c) {
    final b = byId(c.blockId);
    if (b == null) return;
    slash = null;

    // Lists, headings, quotes etc. first turn back into plain text.
    if (b.type != BlockType.paragraph && b.type != BlockType.code) {
      convert(b, BlockType.paragraph);
      focus(b.id, offset: 0);
      return;
    }
    if (b.type == BlockType.code && !b.isEmpty) return;
    if (b.indent > 0) {
      outdent(b);
      focus(b.id, offset: 0);
      return;
    }

    final vis = visibleBlocks;
    final vi = vis.indexOf(b);
    final prev = vi > 0 ? vis[vi - 1] : null;
    if (prev == null) {
      if (b.isEmpty && blocks.length > 1) {
        final next = blocks[1];
        _checkpoint();
        blocks.remove(b);
        _disposeMissing(blocks.map((e) => e.id).toSet());
        if (next.type.isText) focus(next.id, offset: 0);
        _structureChanged();
      }
      return;
    }

    if (prev.type.isText) {
      _checkpoint();
      final caret = prev.text.length;
      prev.text = prev.type.isRich ? prev.text + b.text : RichContent.plain(prev.text.text + b.text.text);
      blocks.remove(b);
      controllerOf(prev.id)?.setContent(prev.text, selection: TextSelection.collapsed(offset: caret));
      _disposeMissing(blocks.map((e) => e.id).toSet());
      focus(prev.id, offset: caret);
      _structureChanged();
    } else {
      // Previous block is an image, divider, etc.: remove this empty line or select that block.
      if (b.isEmpty) {
        _checkpoint();
        blocks.remove(b);
        _disposeMissing(blocks.map((e) => e.id).toSet());
        _structureChanged();
      }
      select(prev.id);
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    for (final n in _focusNodes.values) {
      n.dispose();
    }
    textVersion.dispose();
    history.dispose();
    super.dispose();
  }
}
