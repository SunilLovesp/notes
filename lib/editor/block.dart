import 'package:flutter/cupertino.dart';

import '../core/format.dart';
import '../models/models.dart' show newId;
import 'rich_text.dart';

enum BlockGroup { basic, lists, media, advanced }

enum BlockType {
  paragraph('Text', 'Plain writing', CupertinoIcons.text_alignleft, BlockGroup.basic, ['text', 'plain', 'paragraph']),
  heading1('Heading 1', 'Large section heading', CupertinoIcons.textformat_size, BlockGroup.basic, ['h1', 'title']),
  heading2('Heading 2', 'Medium section heading', CupertinoIcons.textformat, BlockGroup.basic, ['h2', 'subtitle']),
  heading3('Heading 3', 'Small section heading', CupertinoIcons.textformat_alt, BlockGroup.basic, ['h3']),
  bulleted('Bulleted list', 'A simple bulleted list', CupertinoIcons.list_bullet, BlockGroup.lists, [
    'bullet',
    'ul',
    'list',
  ]),
  numbered('Numbered list', 'A list with numbering', CupertinoIcons.list_number, BlockGroup.lists, [
    'number',
    'ol',
    'ordered',
  ]),
  todo('Checklist', 'Track tasks with checkboxes', CupertinoIcons.checkmark_square, BlockGroup.lists, [
    'todo',
    'check',
    'task',
  ]),
  toggle('Toggle', 'Hide content inside', CupertinoIcons.chevron_right_circle, BlockGroup.lists, [
    'collapse',
    'expand',
  ]),
  quote('Quote', 'Capture a quotation', CupertinoIcons.text_quote, BlockGroup.basic, ['blockquote', 'citation']),
  callout('Callout', 'Make writing stand out', CupertinoIcons.lightbulb, BlockGroup.basic, ['note', 'info', 'tip']),
  divider('Divider', 'Separate sections', CupertinoIcons.minus, BlockGroup.basic, ['line', 'hr', 'separator']),
  code('Code', 'Monospaced code snippet', CupertinoIcons.chevron_left_slash_chevron_right, BlockGroup.advanced, [
    'snippet',
    'pre',
  ]),
  table('Table', 'Rows and columns', CupertinoIcons.table, BlockGroup.advanced, ['grid', 'spreadsheet']),
  link('Link', 'Bookmark a web page', CupertinoIcons.link, BlockGroup.advanced, [
    'url',
    'web',
    'bookmark',
    'hyperlink',
  ]),
  date('Date', 'Insert a date or time', CupertinoIcons.calendar, BlockGroup.advanced, ['time', 'today', 'when']),
  image('Image', 'Photo library, camera or files', CupertinoIcons.photo, BlockGroup.media, ['picture', 'photo']),
  file('File', 'Scan a document or attach a PDF or file', CupertinoIcons.paperclip, BlockGroup.media, [
    'attachment',
    'pdf',
    'document',
    'scan',
  ]),
  audio('Audio', 'Record or attach audio', CupertinoIcons.waveform, BlockGroup.media, [
    'sound',
    'music',
    'voice',
    'record',
    'memo',
  ]);

  const BlockType(this.label, this.description, this.icon, this.group, this.keywords);

  final String label;
  final String description;
  final IconData icon;
  final BlockGroup group;
  final List<String> keywords;

  /// Blocks whose main content is an editable text field.
  bool get isText => switch (this) {
    paragraph ||
    heading1 ||
    heading2 ||
    heading3 ||
    bulleted ||
    numbered ||
    todo ||
    toggle ||
    quote ||
    callout ||
    code => true,
    _ => false,
  };

  /// Text blocks that support inline formatting (everything but code).
  bool get isRich => isText && this != code;
  bool get isMedia => this == image || this == file || this == audio;
  bool get isHeading => this == heading1 || this == heading2 || this == heading3;
  bool get isListLike => this == bulleted || this == numbered || this == todo || this == toggle;

  /// Pressing Enter in these continues with a block of the same type.
  bool get continuesOnEnter => this == bulleted || this == numbered || this == todo;

  bool matches(String query) {
    final q = query.toLowerCase().trim();
    if (q.isEmpty) return true;
    final words = label.toLowerCase().split(' ');
    return label.toLowerCase().startsWith(q) ||
        words.any((w) => w.startsWith(q)) ||
        keywords.any((k) => k.startsWith(q));
  }
}

/// One block in a note. Fields not used by a block's [type] stay null.
class Block {
  Block({
    String? id,
    required this.type,
    RichContent? text,
    this.indent = 0,
    this.checked = false,
    this.collapsed = false,
    this.emoji,
    this.colorIndex,
    this.language,
    this.rows,
    this.headerRow = true,
    this.file,
    this.fileName,
    this.fileSize,
    this.caption,
    this.url,
    this.date,
    this.includeTime = false,
  }) : id = id ?? newId(),
       text = text ?? RichContent.empty;

  final String id;
  BlockType type;
  RichContent text;
  int indent;

  bool checked; // todo
  bool collapsed; // toggle
  String? emoji; // callout
  int? colorIndex; // callout background (TextPalette index)
  String? language; // code
  List<List<String>>? rows; // table
  bool headerRow; // table

  /// Attachment file name inside the app's attachments folder (image, file, audio).
  String? file;
  String? fileName;
  int? fileSize;
  String? caption; // image
  String? url; // link
  DateTime? date;
  bool includeTime;

  static const maxIndent = 4;

  factory Block.text(BlockType type, [String text = '']) => Block(type: type, text: RichContent.plain(text));

  factory Block.table({int rows = 3, int cols = 3}) =>
      Block(type: BlockType.table, rows: List.generate(rows, (_) => List.filled(cols, '')));

  bool get isEmpty => switch (type) {
    BlockType.divider || BlockType.image || BlockType.file || BlockType.audio || BlockType.date => false,
    BlockType.table => rows?.every((r) => r.every((c) => c.trim().isEmpty)) ?? true,
    BlockType.link => (url ?? '').isEmpty,
    _ => text.text.trim().isEmpty,
  };

  /// A deep copy, optionally with a fresh id (for duplicating).
  Block copy({bool newIdentity = false}) => Block(
    id: newIdentity ? null : id,
    type: type,
    text: text,
    indent: indent,
    checked: checked,
    collapsed: collapsed,
    emoji: emoji,
    colorIndex: colorIndex,
    language: language,
    rows: rows?.map(List<String>.of).toList(),
    headerRow: headerRow,
    file: file,
    fileName: fileName,
    fileSize: fileSize,
    caption: caption,
    url: url,
    date: date,
    includeTime: includeTime,
  )..extra = extra;

  /// Plain text that counts toward word and character totals.
  String get searchableText => switch (type) {
    BlockType.table => rows?.map((r) => r.join(' ')).join('\n') ?? '',
    BlockType.image => caption ?? '',
    BlockType.link => text.text,
    _ => text.text,
  };

  /// Fields from a newer version of the app, kept so saving here doesn't erase them.
  Map<String, Object?> extra = const {};

  static const _knownKeys = {
    'id', 'type', 'text', 'indent', 'checked', 'collapsed', 'emoji', 'color', 'language', 'rows', //
    'headerRow', 'file', 'fileName', 'fileSize', 'caption', 'url', 'date', 'includeTime',
  };

  Map<String, Object?> toJson() => {
    ...extra,
    'id': id,
    'type': type.name,
    if (text.text.isNotEmpty) 'text': text.toJson(),
    if (indent > 0) 'indent': indent,
    if (checked) 'checked': true,
    if (collapsed) 'collapsed': true,
    'emoji': ?emoji,
    'color': ?colorIndex,
    'language': ?language,
    'rows': ?rows,
    if (type == BlockType.table && !headerRow) 'headerRow': false,
    'file': ?file,
    'fileName': ?fileName,
    'fileSize': ?fileSize,
    'caption': ?caption,
    'url': ?url,
    if (date != null) 'date': date!.toIso8601String(),
    if (includeTime) 'includeTime': true,
  };

  factory Block.fromJson(Map<String, Object?> j) =>
      Block(
          id: j['id'] as String?,
          type: BlockType.values.asNameMap()[j['type']] ?? BlockType.paragraph,
          text: RichContent.fromJson(j['text']),
          indent: (j['indent'] as int? ?? 0).clamp(0, maxIndent),
          checked: j['checked'] == true,
          collapsed: j['collapsed'] == true,
          emoji: j['emoji'] as String?,
          colorIndex: j['color'] as int?,
          language: j['language'] as String?,
          rows: (j['rows'] as List?)?.map((r) => (r as List).map((c) => c.toString()).toList()).toList(),
          headerRow: j['headerRow'] as bool? ?? true,
          file: j['file'] as String?,
          fileName: j['fileName'] as String?,
          fileSize: j['fileSize'] as int?,
          caption: j['caption'] as String?,
          url: j['url'] as String?,
          date: j['date'] == null ? null : DateTime.tryParse(j['date'] as String),
          includeTime: j['includeTime'] == true,
        )
        ..extra = {
          for (final e in j.entries)
            if (!_knownKeys.contains(e.key)) e.key: e.value,
        };
}

// ---------------------------------------------------------------------------
// Markdown import / export. Used for previews, search, templates, migrating
// plain-text notes, copying as text and pasting multi-line text.
// ---------------------------------------------------------------------------

String formatBlockDate(Block b) {
  final d = b.date;
  if (d == null) return '';
  return b.includeTime ? '${Fmt.longDate(d)}, ${Fmt.time(d)}' : Fmt.longDate(d);
}

/// List numbers for each block (0 for non-numbered). Nested lists number independently.
List<int> listNumbers(List<Block> blocks) {
  final counters = <int, int>{};
  return [
    for (final b in blocks)
      () {
        counters.removeWhere((depth, _) => depth > b.indent);
        if (b.type != BlockType.numbered) {
          counters.remove(b.indent);
          return 0;
        }
        return counters[b.indent] = (counters[b.indent] ?? 0) + 1;
      }(),
  ];
}

String blocksToMarkdown(List<Block> blocks) {
  final out = StringBuffer();
  final numbers = listNumbers(blocks);
  for (final (i, b) in blocks.indexed) {
    final number = numbers[i];
    final pad = '  ' * b.indent;
    final t = b.text.text;
    final line = switch (b.type) {
      BlockType.paragraph => t,
      BlockType.heading1 => '# $t',
      BlockType.heading2 => '## $t',
      BlockType.heading3 => '### $t',
      BlockType.bulleted => '- $t',
      BlockType.numbered => '$number. $t',
      BlockType.todo => '[${b.checked ? 'x' : ' '}] $t',
      BlockType.toggle => '▸ $t',
      BlockType.quote => '> $t',
      BlockType.callout => '> ${b.emoji ?? '💡'} $t',
      BlockType.divider => '---',
      BlockType.code => '```${b.language ?? ''}\n$t\n```',
      BlockType.table => (b.rows ?? const []).map((r) => '| ${r.join(' | ')} |').join('\n'),
      BlockType.link => t.isEmpty ? (b.url ?? '') : '$t (${b.url ?? ''})',
      BlockType.date => '📅 ${formatBlockDate(b)}',
      BlockType.image => '🖼 ${b.caption?.isNotEmpty == true ? b.caption : 'Image'}',
      BlockType.file => '📎 ${b.fileName ?? 'File'}',
      BlockType.audio => '🎧 ${b.fileName ?? 'Audio'}',
    };
    out.writeln(line.split('\n').map((l) => '$pad$l').join('\n'));
  }
  return out.toString().trimRight();
}

final _numbered = RegExp(r'^\d+[.)]\s');

/// Parses Markdown-like plain text into blocks. Blank lines are skipped, except one directly
/// after a heading, which becomes an empty paragraph to write into.
List<Block> parseMarkdown(String source) {
  final lines = source.replaceAll('\r\n', '\n').split('\n');
  final blocks = <Block>[];
  var i = 0;
  while (i < lines.length) {
    final raw = lines[i];
    final indentWidth = raw.length - raw.trimLeft().length;
    final indent = (indentWidth ~/ 2).clamp(0, Block.maxIndent);
    final line = raw.trimLeft();

    if (line.startsWith('```')) {
      final lang = line.substring(3).trim();
      final body = <String>[];
      i++;
      while (i < lines.length && !lines[i].trimLeft().startsWith('```')) {
        body.add(lines[i]);
        i++;
      }
      blocks.add(
        Block(
          type: BlockType.code,
          text: RichContent.plain(body.join('\n')),
          language: lang.isEmpty ? null : lang,
          indent: indent,
        ),
      );
      i++;
      continue;
    }

    if (line.trim().isEmpty) {
      if (blocks.isNotEmpty && blocks.last.type.isHeading) blocks.add(Block.text(BlockType.paragraph));
      i++;
      continue;
    }

    Block b;
    if (line.startsWith('### ')) {
      b = Block.text(BlockType.heading3, line.substring(4));
    } else if (line.startsWith('## ')) {
      b = Block.text(BlockType.heading2, line.substring(3));
    } else if (line.startsWith('# ')) {
      b = Block.text(BlockType.heading1, line.substring(2));
    } else if (line == '---' || line == '***') {
      b = Block(type: BlockType.divider);
    } else if (RegExp(r'^\[[ xX]?\]\s?').hasMatch(line)) {
      final m = RegExp(r'^\[([ xX]?)\]\s?').firstMatch(line)!;
      b = Block.text(BlockType.todo, line.substring(m.end))..checked = m.group(1)!.toLowerCase() == 'x';
    } else if (line.startsWith('- ') || line.startsWith('* ') || line == '-' || line.startsWith('• ')) {
      b = Block.text(BlockType.bulleted, line.length > 2 ? line.substring(2) : '');
    } else if (_numbered.hasMatch(line)) {
      b = Block.text(BlockType.numbered, line.substring(_numbered.firstMatch(line)!.end));
    } else if (line.startsWith('> ')) {
      b = Block.text(BlockType.quote, line.substring(2));
    } else if (line.startsWith('▸ ')) {
      b = Block.text(BlockType.toggle, line.substring(2));
    } else {
      b = Block.text(BlockType.paragraph, line);
    }
    b.indent = indent;
    blocks.add(b);
    i++;
  }
  return blocks;
}
