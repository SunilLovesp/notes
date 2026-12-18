import 'dart:async';

import 'package:flutter/material.dart';

import 'rich_text.dart';

/// Zero-width sentinel kept at the start of every block field. Deleting it is how we detect
/// Backspace at the start of a block (iOS reports nothing for Backspace in an empty field).
const sentinel = '\u200B';

/// Receives structural events from a [BlockTextController].
abstract interface class BlockTextHost {
  /// Whether Enter should insert a newline (code blocks) instead of splitting the block.
  bool allowsNewlines(BlockTextController c);

  /// Enter was pressed (or multi-line text pasted). This block now holds the text before the
  /// first newline; [tail] is everything after it (it may contain more newlines).
  /// [before] is the block's content prior to the edit (used for undo).
  void onSplit(BlockTextController c, RichContent before, RichContent tail, {required bool pasted});

  void onBackspaceAtStart(BlockTextController c);

  /// Text changed. [before] is the content prior to the change (used for undo).
  void onTextChanged(BlockTextController c, RichContent before, {required String inserted, required int at});

  /// Inline formatting changed without a text change.
  void onFormatChanged(BlockTextController c, RichContent before);

  void onSelectionChanged(BlockTextController c);
}

/// Styled text copied inside the app, so pasting keeps formatting.
abstract final class RichClipboard {
  static RichContent? content;
}

/// A text controller that keeps per-character formatting in sync with edits and renders it.
class BlockTextController extends TextEditingController {
  BlockTextController({required this.blockId, required RichContent content, required this.host, this.rich = true})
    : _styles = List.of(content.styles),
      super(text: sentinel + content.text) {
    super.value = super.value.copyWith(selection: TextSelection.collapsed(offset: text.length));
  }

  final String blockId;
  final BlockTextHost host;

  /// False for code blocks: no inline formatting is applied or rendered.
  bool rich;

  List<InlineStyle> _styles;

  /// Formatting toggled with a collapsed selection, applied to the next typed characters.
  InlineStyle? pendingStyle;

  bool _silent = false;

  /// The block's text without the sentinel.
  String get plain => text.length > 1 ? text.substring(1) : '';

  RichContent get content => RichContent(plain, _styles);

  /// Selection in content coordinates (sentinel excluded).
  TextSelection get contentSelection {
    final s = selection;
    if (!s.isValid) return TextSelection.collapsed(offset: plain.length);
    int m(int o) => (o - 1).clamp(0, plain.length);
    return TextSelection(baseOffset: m(s.baseOffset), extentOffset: m(s.extentOffset));
  }

  set contentSelection(TextSelection s) {
    int m(int o) => (o + 1).clamp(1, text.length);
    _silent = true;
    super.value = value.copyWith(
      selection: TextSelection(baseOffset: m(s.baseOffset), extentOffset: m(s.extentOffset)),
      composing: TextRange.empty,
    );
    _silent = false;
  }

  /// Replaces the content (used by undo/redo and structural edits) without firing host events.
  void setContent(RichContent c, {TextSelection? selection}) {
    _silent = true;
    _styles = List.of(c.styles);
    final sel = selection ?? TextSelection.collapsed(offset: c.length);
    int m(int o) => (o + 1).clamp(1, c.length + 1);
    super.value = TextEditingValue(
      text: sentinel + c.text,
      selection: TextSelection(baseOffset: m(sel.baseOffset), extentOffset: m(sel.extentOffset)),
    );
    _silent = false;
  }

  TextSelection _clamp(TextSelection s, int length) {
    if (!s.isValid) return s;
    int c(int o) => o.clamp(1, length);
    return s.copyWith(baseOffset: c(s.baseOffset), extentOffset: c(s.extentOffset));
  }

  InlineStyle _styleForInsertAt(int at) {
    if (pendingStyle != null) return pendingStyle!;
    if (!rich) return InlineStyle.plain;
    final src = at > 0 && at <= _styles.length
        ? _styles[at - 1]
        : (_styles.isNotEmpty ? _styles.first : InlineStyle.plain);
    // Links and inline code don't extend to newly typed text.
    return src.withLink(null).withFormat(InlineFormat.code, false);
  }

  @override
  set value(TextEditingValue newValue) {
    if (_silent) {
      super.value = newValue;
      return;
    }
    final old = super.value;

    // Backspace at the very start removes the sentinel.
    if (!newValue.text.startsWith(sentinel)) {
      if (old.text.startsWith(sentinel) && newValue.text == old.text.substring(1)) {
        // Re-assert the old value so the platform's view stays in sync, then report.
        _silent = true;
        super.value = old.copyWith(selection: const TextSelection.collapsed(offset: 1), composing: TextRange.empty);
        _silent = false;
        scheduleMicrotask(() => host.onBackspaceAtStart(this));
        return;
      }
      // Anything else (e.g. select-all then type) — put the sentinel back.
      TextRange shift(TextRange r) => r.isValid ? TextRange(start: r.start + 1, end: r.end + 1) : r;
      newValue = TextEditingValue(
        text: sentinel + newValue.text,
        selection: newValue.selection.isValid
            ? newValue.selection.copyWith(
                baseOffset: newValue.selection.baseOffset + 1,
                extentOffset: newValue.selection.extentOffset + 1,
              )
            : newValue.selection,
        composing: shift(newValue.composing),
      );
    }
    newValue = newValue.copyWith(selection: _clamp(newValue.selection, newValue.text.length));

    final oldPlain = old.text.length > 1 ? old.text.substring(1) : '';
    final newPlain = newValue.text.substring(1);

    if (oldPlain == newPlain) {
      final moved = old.selection != newValue.selection;
      super.value = newValue;
      if (moved) {
        pendingStyle = null;
        host.onSelectionChanged(this);
      }
      return;
    }

    // Find the edited range by trimming the common prefix and suffix.
    var p = 0;
    final maxP = oldPlain.length < newPlain.length ? oldPlain.length : newPlain.length;
    while (p < maxP && oldPlain.codeUnitAt(p) == newPlain.codeUnitAt(p)) {
      p++;
    }
    // Prefer the caret as the edit point when typing repeated characters ("aa" → "aaa").
    final caret = newValue.selection.isValid ? newValue.selection.extentOffset - 1 : -1;
    var s = 0;
    while (s < oldPlain.length - p &&
        s < newPlain.length - p &&
        oldPlain.codeUnitAt(oldPlain.length - 1 - s) == newPlain.codeUnitAt(newPlain.length - 1 - s)) {
      s++;
    }
    final insertedLen = newPlain.length - p - s;
    if (caret >= 0 && insertedLen > 0 && caret - insertedLen < p && caret - insertedLen >= 0) {
      final shiftBy = p - (caret - insertedLen);
      if (shiftBy > 0 && shiftBy <= s + insertedLen) {
        p -= shiftBy;
        s += shiftBy;
      }
    }
    final inserted = newPlain.substring(p, newPlain.length - s);
    final removedEnd = oldPlain.length - s;

    final before = content;
    final clip = RichClipboard.content;
    final insertedStyles = clip != null && clip.text == inserted && rich
        ? clip.styles
        : List.filled(inserted.length, _styleForInsertAt(p));
    _styles = [..._styles.sublist(0, p), ...insertedStyles, ..._styles.sublist(removedEnd)];

    final newline = inserted.indexOf('\n');
    if (newline >= 0 && !host.allowsNewlines(this)) {
      final cut = p + newline;
      final all = RichContent(newPlain, _styles);
      final tail = all.slice(cut + 1);
      final head = all.slice(0, cut);
      _styles = List.of(head.styles);
      _silent = true;
      super.value = TextEditingValue(
        text: sentinel + head.text,
        selection: TextSelection.collapsed(offset: cut + 1),
      );
      _silent = false;
      // More text after the newline means a paste (lines become blocks), not a plain Enter.
      final pasted = newline < inserted.length - 1;
      host.onSplit(this, before, tail, pasted: pasted);
      return;
    }

    super.value = newValue;
    host.onTextChanged(this, before, inserted: inserted, at: p);
  }

  // ---------- Formatting ----------

  /// The formatting at the caret (or shared by the whole selection), for toolbar state.
  InlineStyle get activeStyle {
    final sel = contentSelection;
    if (sel.isCollapsed) return pendingStyle ?? _styleForInsertAt(sel.start).withLink(_linkAt(sel.start));
    final range = _styles.sublist(sel.start, sel.end);
    if (range.isEmpty) return InlineStyle.plain;
    bool all(InlineFormat f) => range.every((s) => s.has(f));
    final first = range.first;
    return InlineStyle(
      bold: all(InlineFormat.bold),
      italic: all(InlineFormat.italic),
      underline: all(InlineFormat.underline),
      strike: all(InlineFormat.strike),
      code: all(InlineFormat.code),
      color: range.every((s) => s.color == first.color) ? first.color : null,
      highlight: range.every((s) => s.highlight == first.highlight) ? first.highlight : null,
      link: range.every((s) => s.link == first.link) ? first.link : null,
    );
  }

  String? _linkAt(int i) {
    if (i < _styles.length && _styles[i].link != null) return _styles[i].link;
    if (i > 0 && i - 1 < _styles.length) return _styles[i - 1].link;
    return null;
  }

  /// The link under the caret, with its range, for "open / edit / remove link".
  ({String url, int start, int end})? get linkAtCaret {
    final sel = contentSelection;
    final i = sel.start < _styles.length && _styles[sel.start].link != null ? sel.start : sel.start - 1;
    if (i < 0 || i >= _styles.length || _styles[i].link == null) return null;
    final url = _styles[i].link!;
    var a = i, b = i + 1;
    while (a > 0 && _styles[a - 1].link == url) {
      a--;
    }
    while (b < _styles.length && _styles[b].link == url) {
      b++;
    }
    return (url: url, start: a, end: b);
  }

  void _restyle(InlineStyle Function(InlineStyle) f, {int? start, int? end}) {
    final sel = contentSelection;
    final a = start ?? sel.start, b = end ?? sel.end;
    if (a == b) {
      pendingStyle = f(pendingStyle ?? _styleForInsertAt(a));
      notifyListeners();
      return;
    }
    final before = content;
    _styles = [for (var i = 0; i < _styles.length; i++) i >= a && i < b ? f(_styles[i]) : _styles[i]];
    notifyListeners();
    host.onFormatChanged(this, before);
  }

  void toggleFormat(InlineFormat f) {
    if (!rich) return;
    final on = !activeStyle.has(f);
    _restyle((s) => s.withFormat(f, on));
  }

  void setColor(int? color) => rich ? _restyle((s) => s.withColor(color)) : null;
  void setHighlight(int? highlight) => rich ? _restyle((s) => s.withHighlight(highlight)) : null;

  /// Links the selection, or the link under the caret when the selection is collapsed.
  void setLink(String? url, {int? start, int? end}) =>
      rich ? _restyle((s) => s.withLink(url), start: start, end: end) : null;

  /// Removes all inline formatting from the selection.
  void clearFormatting() => _restyle((_) => InlineStyle.plain);

  /// Called before copy/cut so pasting inside the app keeps formatting.
  void captureSelectionForClipboard() {
    final sel = contentSelection;
    RichClipboard.content = sel.isCollapsed ? null : content.slice(sel.start, sel.end);
  }

  // ---------- Rendering ----------

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final composing = withComposing && value.isComposingRangeValid ? value.composing : TextRange.empty;
    final children = <InlineSpan>[const TextSpan(text: sentinel)];
    final p = plain;
    if (!rich) {
      children.add(TextSpan(text: p));
      return TextSpan(style: style, children: children);
    }
    var start = 0;
    bool inComposing(int i) => composing.isValid && i + 1 >= composing.start && i + 1 < composing.end;
    for (var i = 1; i <= p.length; i++) {
      if (i == p.length || _styles[i] != _styles[start] || inComposing(i) != inComposing(start)) {
        var ts = inlineTextStyle(_styles[start], context);
        if (inComposing(start)) {
          ts = ts.copyWith(
            decoration: TextDecoration.combine([if (ts.decoration != null) ts.decoration!, TextDecoration.underline]),
          );
        }
        children.add(TextSpan(text: p.substring(start, i), style: ts));
        start = i;
      }
    }
    return TextSpan(style: style, children: children);
  }
}
