import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Inline formatting toggles.
enum InlineFormat { bold, italic, underline, strike, code }

/// Formatting applied to a single character of a text block.
@immutable
class InlineStyle {
  const InlineStyle({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.code = false,
    this.color,
    this.highlight,
    this.link,
  });

  final bool bold;
  final bool italic;
  final bool underline;
  final bool strike;
  final bool code;

  /// Index into [TextPalette.colors], or null for the default ink.
  final int? color;

  /// Index into [TextPalette.colors] used as a background, or null for none.
  final int? highlight;
  final String? link;

  static const plain = InlineStyle();

  bool has(InlineFormat f) => switch (f) {
    InlineFormat.bold => bold,
    InlineFormat.italic => italic,
    InlineFormat.underline => underline,
    InlineFormat.strike => strike,
    InlineFormat.code => code,
  };

  InlineStyle withFormat(InlineFormat f, bool on) => InlineStyle(
    bold: f == InlineFormat.bold ? on : bold,
    italic: f == InlineFormat.italic ? on : italic,
    underline: f == InlineFormat.underline ? on : underline,
    strike: f == InlineFormat.strike ? on : strike,
    code: f == InlineFormat.code ? on : code,
    color: color,
    highlight: highlight,
    link: link,
  );

  InlineStyle withColor(int? v) => InlineStyle(
    bold: bold,
    italic: italic,
    underline: underline,
    strike: strike,
    code: code,
    color: v,
    highlight: highlight,
    link: link,
  );
  InlineStyle withHighlight(int? v) => InlineStyle(
    bold: bold,
    italic: italic,
    underline: underline,
    strike: strike,
    code: code,
    color: color,
    highlight: v,
    link: link,
  );
  InlineStyle withLink(String? v) => InlineStyle(
    bold: bold,
    italic: italic,
    underline: underline,
    strike: strike,
    code: code,
    color: color,
    highlight: highlight,
    link: v,
  );

  Map<String, Object?> toJson() => {
    if (bold) 'b': 1,
    if (italic) 'i': 1,
    if (underline) 'u': 1,
    if (strike) 's': 1,
    if (code) 'c': 1,
    if (color != null) 'fg': color,
    if (highlight != null) 'bg': highlight,
    if (link != null) 'a': link,
  };

  factory InlineStyle.fromJson(Map<String, Object?> j) => InlineStyle(
    bold: j['b'] == 1,
    italic: j['i'] == 1,
    underline: j['u'] == 1,
    strike: j['s'] == 1,
    code: j['c'] == 1,
    color: j['fg'] as int?,
    highlight: j['bg'] as int?,
    link: j['a'] as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is InlineStyle &&
      other.bold == bold &&
      other.italic == italic &&
      other.underline == underline &&
      other.strike == strike &&
      other.code == code &&
      other.color == color &&
      other.highlight == highlight &&
      other.link == link;

  @override
  int get hashCode => Object.hash(bold, italic, underline, strike, code, color, highlight, link);
}

/// Text with per-character formatting. Immutable; edits produce new instances.
@immutable
class RichContent {
  RichContent(this.text, List<InlineStyle> styles)
    : styles = List.unmodifiable(styles),
      assert(styles.length == text.length, 'styles must match text length');

  factory RichContent.plain(String text, [InlineStyle style = InlineStyle.plain]) =>
      RichContent(text, List.filled(text.length, style));

  static final empty = RichContent('', const []);

  final String text;
  final List<InlineStyle> styles;

  bool get isEmpty => text.isEmpty;
  bool get isNotEmpty => text.isNotEmpty;
  int get length => text.length;

  /// Consecutive characters sharing a style.
  List<(String, InlineStyle)> get runs {
    final out = <(String, InlineStyle)>[];
    var start = 0;
    for (var i = 1; i <= text.length; i++) {
      if (i == text.length || styles[i] != styles[start]) {
        out.add((text.substring(start, i), styles[start]));
        start = i;
      }
    }
    return out;
  }

  RichContent slice(int start, [int? end]) {
    final e = end ?? text.length;
    return RichContent(text.substring(start, e), styles.sublist(start, e));
  }

  RichContent operator +(RichContent other) => RichContent(text + other.text, [...styles, ...other.styles]);

  List<Object?> toJson() => [
    for (final (t, s) in runs) {'t': t, ...s.toJson()},
  ];

  factory RichContent.fromJson(Object? j) {
    if (j is String) return RichContent.plain(j);
    if (j is! List) return empty;
    final buf = StringBuffer();
    final styles = <InlineStyle>[];
    for (final run in j.cast<Map<String, Object?>>()) {
      final t = run['t'] as String? ?? '';
      buf.write(t);
      styles.addAll(List.filled(t.length, InlineStyle.fromJson(run)));
    }
    return RichContent(buf.toString(), styles);
  }

  @override
  bool operator ==(Object other) => other is RichContent && other.text == text && listEquals(other.styles, styles);

  @override
  int get hashCode => Object.hash(text, Object.hashAll(styles));
}

/// Named text and highlight colours tuned to the warm palette, with light and dark variants.
class TextPalette {
  const TextPalette._(this.name, this.lightText, this.darkText, this.lightBg, this.darkBg);

  final String name;
  final Color lightText;
  final Color darkText;
  final Color lightBg;
  final Color darkBg;

  Color text(Brightness b) => b == Brightness.dark ? darkText : lightText;
  Color background(Brightness b) => b == Brightness.dark ? darkBg : lightBg;

  static const colors = [
    TextPalette._('Gray', Color(0xFF8A857C), Color(0xFFA8A39A), Color(0xFFEDEAE4), Color(0xFF34322F)),
    TextPalette._('Brown', Color(0xFF8B6A4F), Color(0xFFB8977A), Color(0xFFF1E6DC), Color(0xFF3B312A)),
    TextPalette._('Orange', Color(0xFFB8682E), Color(0xFFD9935C), Color(0xFFF8E6D6), Color(0xFF45321F)),
    TextPalette._('Yellow', Color(0xFFA8831F), Color(0xFFD4B45A), Color(0xFFF7EDCB), Color(0xFF433A1E)),
    TextPalette._('Green', Color(0xFF4E7A5E), Color(0xFF7FAE8E), Color(0xFFE2EEE5), Color(0xFF25362B)),
    TextPalette._('Blue', Color(0xFF4F6F96), Color(0xFF8CA8CC), Color(0xFFE1E9F3), Color(0xFF26303D)),
    TextPalette._('Purple', Color(0xFF76609A), Color(0xFFAD98CC), Color(0xFFEBE4F3), Color(0xFF332B3E)),
    TextPalette._('Pink', Color(0xFFA5577A), Color(0xFFD48FAF), Color(0xFFF6E2EB), Color(0xFF402A34)),
    TextPalette._('Red', Color(0xFFB0473A), Color(0xFFDF8B7E), Color(0xFFF7E0DC), Color(0xFF46282A)),
  ];

  static TextPalette? at(int? i) => i == null || i < 0 || i >= colors.length ? null : colors[i];
}

/// Monospace family used for code blocks and inline code.
const monoFamily = 'Menlo';
const monoFallback = ['SF Mono', 'Courier New', 'monospace'];

TextStyle inlineTextStyle(InlineStyle s, BuildContext context) {
  final b = Theme.of(context).brightness;
  final c = context.colors;
  final decorations = [
    if (s.underline || s.link != null) TextDecoration.underline,
    if (s.strike) TextDecoration.lineThrough,
  ];
  return TextStyle(
    fontWeight: s.bold ? FontWeight.w700 : null,
    fontStyle: s.italic ? FontStyle.italic : null,
    decoration: decorations.isEmpty ? null : TextDecoration.combine(decorations),
    decorationColor: s.link != null ? c.accent.withValues(alpha: 0.6) : null,
    color: s.link != null ? c.accent : TextPalette.at(s.color)?.text(b),
    backgroundColor: s.code ? c.fill : TextPalette.at(s.highlight)?.background(b),
    fontFamily: s.code ? monoFamily : null,
    fontFamilyFallback: s.code ? monoFallback : null,
  );
}

/// Builds display spans for read-only rendering. Links get tap handlers via [onLink].
TextSpan richSpan(RichContent content, BuildContext context, {TextStyle? base, void Function(String url)? onLink}) {
  return TextSpan(
    style: base,
    children: [
      for (final (t, s) in content.runs)
        TextSpan(
          text: t,
          style: inlineTextStyle(s, context),
          recognizer: s.link != null && onLink != null ? (TapGestureRecognizer()..onTap = () => onLink(s.link!)) : null,
        ),
    ],
  );
}
