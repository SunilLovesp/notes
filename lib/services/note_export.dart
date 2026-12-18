import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart' show Color;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/format.dart';
import '../editor/block.dart';
import '../editor/rich_text.dart';
import '../models/models.dart';
import '../state/workspace_store.dart';
import 'attachments.dart';

/// Fonts for PDF export (Roboto ships with the app; see assets/fonts).
class PdfFonts {
  PdfFonts({required this.regular, required this.bold, required this.italic, required this.boldItalic});

  final pw.Font regular, bold, italic, boldItalic;
  final mono = pw.Font.courier();
  final monoBold = pw.Font.courierBold();

  static PdfFonts? _cached;

  static Future<PdfFonts> load({Future<ByteData> Function(String)? loader}) async {
    if (_cached != null && loader == null) return _cached!;
    final load = loader ?? rootBundle.load;
    Future<pw.Font> f(String name) async => pw.Font.ttf(await load('assets/fonts/Roboto-$name.ttf'));
    final fonts = PdfFonts(
      regular: await f('Regular'),
      bold: await f('Bold'),
      italic: await f('Italic'),
      boldItalic: await f('BoldItalic'),
    );
    if (loader == null) _cached = fonts;
    return fonts;
  }
}

/// Emoji and other symbols the PDF fonts can't draw, plus the editor's zero-width sentinel.
final _unsupported = RegExp(
  '[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}\u{FE00}-\u{FE0F}\u{200B}-\u{200D}\u{E0020}-\u{E007F}]',
  unicode: true,
);

String pdfSafe(String s) => s.replaceAll(_unsupported, '').replaceAll('\t', '    ');

const _ink = PdfColor.fromInt(0xFF2B2A27);
const _secondary = PdfColor.fromInt(0xFF6F6B64);
const _line = PdfColor.fromInt(0xFFE3DED4);
const _fill = PdfColor.fromInt(0xFFF4F1EA);

PdfColor _pdfColor(Color c) => PdfColor.fromInt(c.toARGB32());

/// Builds a PDF of [note]. [meta] is a line shown under the title (collection, tags, date).
Future<Uint8List> buildNotePdf(Note note, {String meta = '', PdfFonts? fonts}) async {
  final f = fonts ?? await PdfFonts.load();
  final theme = pw.ThemeData.withFont(base: f.regular, bold: f.bold, italic: f.italic, boldItalic: f.boldItalic);
  final doc = pw.Document(title: pdfSafe(note.displayTitle), creator: 'Notes', theme: theme);
  final numbers = listNumbers(note.blocks);

  pw.TextStyle base(double size, {PdfColor color = _ink}) =>
      pw.TextStyle(fontSize: size, color: color, lineSpacing: size * 0.3);

  pw.Widget rich(RichContent content, pw.TextStyle style) {
    if (content.isEmpty) return pw.SizedBox(height: style.fontSize! * 1.2);
    return pw.RichText(
      text: pw.TextSpan(
        style: style,
        children: [
          for (final (t, s) in content.runs)
            pw.TextSpan(
              text: pdfSafe(t),
              style: pw.TextStyle(
                font: s.code
                    ? (s.bold ? f.monoBold : f.mono)
                    : s.bold && s.italic
                    ? f.boldItalic
                    : s.bold
                    ? f.bold
                    : s.italic
                    ? f.italic
                    : null,
                color: s.link != null
                    ? const PdfColor.fromInt(0xFF4F6F96)
                    : TextPalette.at(s.color) != null
                    ? _pdfColor(TextPalette.at(s.color)!.lightText)
                    : null,
                background: TextPalette.at(s.highlight) != null
                    ? pw.BoxDecoration(color: _pdfColor(TextPalette.at(s.highlight)!.lightBg))
                    : s.code
                    ? const pw.BoxDecoration(color: _fill)
                    : null,
                decoration: pw.TextDecoration.combine([
                  if (s.underline || s.link != null) pw.TextDecoration.underline,
                  if (s.strike) pw.TextDecoration.lineThrough,
                ]),
              ),
            ),
        ],
      ),
    );
  }

  Future<pw.Widget?> block(int i, Block b) async {
    final body = base(11.5);
    pw.Widget lead(String marker, pw.Widget child, {double width = 16}) => pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(
          width: width,
          child: pw.Text(marker, style: body),
        ),
        pw.Expanded(child: child),
      ],
    );
    final w = switch (b.type) {
      BlockType.paragraph => rich(b.text, body),
      BlockType.heading1 => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 10),
        child: rich(b.text, base(20).copyWith(font: f.bold)),
      ),
      BlockType.heading2 => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 8),
        child: rich(b.text, base(16).copyWith(font: f.bold)),
      ),
      BlockType.heading3 => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 6),
        child: rich(b.text, base(13.5).copyWith(font: f.bold)),
      ),
      BlockType.bulleted => lead('•', rich(b.text, body)),
      BlockType.numbered => lead('${numbers[i]}.', rich(b.text, body), width: 20),
      BlockType.toggle => lead('›', rich(b.text, body)),
      BlockType.todo => pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            width: 10,
            height: 10,
            margin: const pw.EdgeInsets.only(top: 2.5, right: 7),
            decoration: pw.BoxDecoration(
              color: b.checked ? const PdfColor.fromInt(0xFF5E8B73) : null,
              border: pw.Border.all(color: b.checked ? const PdfColor.fromInt(0xFF5E8B73) : _secondary, width: 1),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(2)),
            ),
          ),
          pw.Expanded(
            child: rich(
              b.text,
              b.checked ? body.copyWith(color: _secondary, decoration: pw.TextDecoration.lineThrough) : body,
            ),
          ),
        ],
      ),
      BlockType.quote => pw.Container(
        padding: const pw.EdgeInsets.only(left: 10),
        decoration: const pw.BoxDecoration(
          border: pw.Border(left: pw.BorderSide(color: _line, width: 3)),
        ),
        child: rich(b.text, body.copyWith(font: f.italic, color: _secondary)),
      ),
      BlockType.callout => pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          color: TextPalette.at(b.colorIndex) != null ? _pdfColor(TextPalette.at(b.colorIndex)!.lightBg) : _fill,
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
        ),
        child: rich(b.text, body),
      ),
      BlockType.divider => pw.Divider(color: _line, thickness: 0.8),
      BlockType.code => pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.all(10),
        decoration: const pw.BoxDecoration(color: _fill, borderRadius: pw.BorderRadius.all(pw.Radius.circular(6))),
        child: pw.Text(
          pdfSafe(b.text.text),
          style: pw.TextStyle(font: f.mono, fontSize: 9.5, color: _ink),
        ),
      ),
      BlockType.table when b.rows != null && b.rows!.isNotEmpty => pw.TableHelper.fromTextArray(
        data: [
          for (final r in b.rows!) [for (final cell in r) pdfSafe(cell)],
        ],
        headerCount: b.headerRow ? 1 : 0,
        headerStyle: base(10).copyWith(font: f.bold),
        cellStyle: base(10),
        headerDecoration: const pw.BoxDecoration(color: _fill),
        border: pw.TableBorder.all(color: _line, width: 0.6),
        cellAlignment: pw.Alignment.centerLeft,
      ),
      BlockType.link when b.url != null => pw.UrlLink(
        destination: b.url!,
        child: pw.Text(
          pdfSafe(b.text.isEmpty ? b.url! : '${b.text.text} — ${b.url}'),
          style: body.copyWith(color: const PdfColor.fromInt(0xFF4F6F96), decoration: pw.TextDecoration.underline),
        ),
      ),
      BlockType.date when b.date != null => pw.Text(
        b.includeTime ? Fmt.dayAndTime(b.date!) : Fmt.longDate(b.date!),
        style: body.copyWith(color: _secondary),
      ),
      BlockType.image => await _image(b, body),
      BlockType.file || BlockType.audio => pw.Text(
        pdfSafe('Attachment: ${b.fileName ?? b.file ?? 'file'}'),
        style: body.copyWith(color: _secondary, font: f.italic),
      ),
      _ => null,
    };
    if (w == null) return null;
    return pw.Padding(
      padding: pw.EdgeInsets.only(left: 18.0 * b.indent, bottom: 6),
      child: w,
    );
  }

  final children = <pw.Widget>[];
  for (final (i, b) in note.blocks.indexed) {
    final w = await block(i, b);
    if (w != null) children.add(w);
  }

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.copyWith(marginLeft: 56, marginRight: 56, marginTop: 56, marginBottom: 56),
      footer: (ctx) => pw.Container(
        alignment: pw.Alignment.centerRight,
        margin: const pw.EdgeInsets.only(top: 12),
        child: pw.Text('${ctx.pageNumber} / ${ctx.pagesCount}', style: base(8.5, color: _secondary)),
      ),
      build: (_) => [
        pw.Text(pdfSafe(note.displayTitle), style: base(26).copyWith(font: f.bold)),
        if (meta.isNotEmpty) ...[pw.SizedBox(height: 4), pw.Text(pdfSafe(meta), style: base(9.5, color: _secondary))],
        pw.SizedBox(height: 10),
        pw.Divider(color: _line, thickness: 0.8),
        pw.SizedBox(height: 8),
        ...children,
      ],
    ),
  );
  return doc.save();
}

Future<pw.Widget> _image(Block b, pw.TextStyle body) async {
  if (b.file == null || !Attachments.exists(b.file)) {
    return pw.Text('[Image]', style: body.copyWith(color: _secondary));
  }
  try {
    final bytes = await Attachments.file(b.file!).readAsBytes();
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.ClipRRect(
          horizontalRadius: 6,
          verticalRadius: 6,
          child: pw.Image(pw.MemoryImage(bytes), height: 280, fit: pw.BoxFit.contain),
        ),
        if ((b.caption ?? '').isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 4),
            child: pw.Text(pdfSafe(b.caption!), style: body.copyWith(fontSize: 9.5, color: _secondary)),
          ),
      ],
    );
  } catch (_) {
    // HEIC and other formats the PDF library can't embed.
    return pw.Text(pdfSafe('[Image: ${b.fileName ?? 'photo'}]'), style: body.copyWith(color: _secondary));
  }
}

/// "Collection · #tag · Edited …" line for exports.
String exportMeta(WorkspaceStore store, Note n) => [
  if (n.collectionId != null) store.pathLabel(n.collectionId!),
  ...store.tagsOf(n).map((t) => '#${t.name}'),
  'Edited ${Fmt.longDate(n.updatedAt)}',
].join('  ·  ');

/// Writes a PDF of [note] to a temporary file and returns its path.
Future<String> exportNotePdf(WorkspaceStore store, Note note) async {
  final bytes = await buildNotePdf(note, meta: exportMeta(store, note));
  final name = note.displayTitle.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-').trim();
  final dir = await Directory.systemTemp.createTemp('share-');
  final file = File('${dir.path}/${name.isEmpty ? 'Note' : name}.pdf');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

// ---------------------------------------------------------------------------
// HTML
// ---------------------------------------------------------------------------

const _htmlEscape = HtmlEscape(
  HtmlEscapeMode(name: 'text', escapeLtGt: true, escapeQuot: true, escapeApos: true, escapeSlash: false),
);
String _esc(String s) => _htmlEscape.convert(s);

String _cssColor(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

String richToHtml(RichContent content) {
  final out = StringBuffer();
  for (final (t, s) in content.runs) {
    var h = _esc(t.replaceAll('\u200B', '')).replaceAll('\n', '<br>');
    if (s.code) h = '<code>$h</code>';
    if (s.bold) h = '<strong>$h</strong>';
    if (s.italic) h = '<em>$h</em>';
    if (s.underline) h = '<u>$h</u>';
    if (s.strike) h = '<s>$h</s>';
    final styles = [
      if (TextPalette.at(s.color) != null) 'color:${_cssColor(TextPalette.at(s.color)!.lightText)}',
      if (TextPalette.at(s.highlight) != null) 'background:${_cssColor(TextPalette.at(s.highlight)!.lightBg)}',
    ];
    if (styles.isNotEmpty) h = '<span style="${styles.join(';')}">$h</span>';
    if (s.link != null) h = '<a href="${_esc(s.link!)}">$h</a>';
    out.write(h);
  }
  return out.toString();
}

/// Renders blocks as HTML. [attachmentHref] maps an attachment file name to a link (or null
/// if the file isn't included).
String blocksToHtml(List<Block> blocks, {String? Function(Block b)? attachmentHref}) {
  final out = StringBuffer();
  final numbers = listNumbers(blocks);
  for (final (i, b) in blocks.indexed) {
    final indent = b.indent > 0 ? ' style="margin-left:${b.indent * 24}px"' : '';
    final t = richToHtml(b.text);
    final href = attachmentHref?.call(b);
    out.writeln(switch (b.type) {
      BlockType.paragraph => t.isEmpty ? '<p$indent>&nbsp;</p>' : '<p$indent>$t</p>',
      BlockType.heading1 => '<h1$indent>$t</h1>',
      BlockType.heading2 => '<h2$indent>$t</h2>',
      BlockType.heading3 => '<h3$indent>$t</h3>',
      BlockType.bulleted => '<div class="li"$indent><span class="m">•</span><div>$t</div></div>',
      BlockType.numbered => '<div class="li"$indent><span class="m">${numbers[i]}.</span><div>$t</div></div>',
      BlockType.toggle => '<details$indent open><summary>$t</summary></details>',
      BlockType.todo =>
        '<div class="li todo${b.checked ? ' done' : ''}"$indent>'
            '<input type="checkbox" disabled${b.checked ? ' checked' : ''}><div>$t</div></div>',
      BlockType.quote => '<blockquote$indent>$t</blockquote>',
      BlockType.callout =>
        '<div class="callout"$indent${TextPalette.at(b.colorIndex) != null ? ' style="background:${_cssColor(TextPalette.at(b.colorIndex)!.lightBg)}"' : ''}>'
            '${b.emoji != null ? '<span class="e">${_esc(b.emoji!)}</span>' : ''}<div>$t</div></div>',
      BlockType.divider => '<hr>',
      BlockType.code => '<pre$indent><code>${_esc(b.text.text)}</code></pre>',
      BlockType.table when b.rows != null =>
        '<table$indent>${[for (final (r, row) in b.rows!.indexed) '<tr>${row.map((c) => b.headerRow && r == 0 ? '<th>${_esc(c)}</th>' : '<td>${_esc(c)}</td>').join()}</tr>'].join()}</table>',
      BlockType.link when b.url != null =>
        '<p$indent><a href="${_esc(b.url!)}">${b.text.isEmpty ? _esc(b.url!) : t}</a></p>',
      BlockType.date when b.date != null =>
        '<p class="date"$indent>${_esc(b.includeTime ? Fmt.dayAndTime(b.date!) : Fmt.longDate(b.date!))}</p>',
      BlockType.image =>
        href == null
            ? '<p class="att"$indent>[Image]</p>'
            : '<figure$indent><img src="$href" alt="${_esc(b.caption ?? '')}">'
                  '${(b.caption ?? '').isEmpty ? '' : '<figcaption>${_esc(b.caption!)}</figcaption>'}</figure>',
      BlockType.audio when href != null =>
        '<p$indent><audio controls src="$href"></audio><br><span class="att">${_esc(b.fileName ?? '')}</span></p>',
      BlockType.file || BlockType.audio =>
        href == null
            ? '<p class="att"$indent>${_esc(b.fileName ?? 'Attachment')}</p>'
            : '<p class="att"$indent><a href="$href">${_esc(b.fileName ?? 'Attachment')}</a></p>',
      _ => '',
    });
  }
  return out.toString();
}

const _css = '''
:root{color-scheme:light dark;--bg:#F7F6F2;--card:#FFFEFB;--ink:#2B2A27;--sub:#6F6B64;--line:#E3DED4;--fill:#F1EDE5;--accent:#5E8B73}
@media (prefers-color-scheme:dark){:root{--bg:#191918;--card:#232321;--ink:#ECE9E3;--sub:#A29E96;--line:#3A3936;--fill:#2C2B29;--accent:#7FA793}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);font:17px/1.6 -apple-system,BlinkMacSystemFont,"Helvetica Neue",sans-serif}
main{max-width:720px;margin:0 auto;padding:48px 24px 96px}a{color:var(--accent)}
h1.title{font-size:34px;line-height:1.2;margin:0 0 6px}.meta{color:var(--sub);font-size:14px;margin-bottom:28px}
h1{font-size:26px}h2{font-size:21px}h3{font-size:18px}h1,h2,h3{margin:24px 0 6px;line-height:1.3}p{margin:4px 0}
.li{display:flex;gap:8px;margin:3px 0}.li .m{color:var(--sub);min-width:16px}.todo.done div{color:var(--sub);text-decoration:line-through}
blockquote{margin:8px 0;padding-left:14px;border-left:3px solid var(--line);color:var(--sub);font-style:italic}
.callout{display:flex;gap:10px;background:var(--fill);border-radius:10px;padding:12px 14px;margin:8px 0}
pre{background:var(--fill);border-radius:10px;padding:12px 14px;overflow:auto;font-size:14px}code{font-family:ui-monospace,Menlo,monospace;background:var(--fill);border-radius:4px;padding:0 3px}
pre code{background:none;padding:0}hr{border:0;border-top:1px solid var(--line);margin:18px 0}
table{border-collapse:collapse;margin:10px 0}td,th{border:1px solid var(--line);padding:6px 10px;text-align:left}th{background:var(--fill)}
figure{margin:12px 0}img{max-width:100%;border-radius:10px}figcaption,.att,.date{color:var(--sub);font-size:14px}
ul.index{list-style:none;padding:0}ul.index li{padding:10px 0;border-bottom:1px solid var(--line)}ul.index .sub{color:var(--sub);font-size:14px}
h2.folder{font-size:13px;letter-spacing:.06em;text-transform:uppercase;color:var(--sub);margin-top:32px}
''';

String _page(String title, String body, {String back = ''}) =>
    '<!doctype html><html lang="en"><head><meta charset="utf-8">'
    '<meta name="viewport" content="width=device-width,initial-scale=1"><title>${_esc(title)}</title>'
    '<link rel="stylesheet" href="${back}style.css"></head><body><main>$body</main></body></html>';

/// Exports every note as a small website: an index grouped by collection, one page per note,
/// and attachments. Locked notes are listed without content. Returns the zip's path.
Future<String> exportHtmlZip(WorkspaceStore store, {Directory? outDir}) async {
  final dir = outDir ?? Directory.systemTemp;
  final now = DateTime.now();
  final stamp =
      '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
      '${now.hour.toString().padLeft(2, '0')}.${now.minute.toString().padLeft(2, '0')}';
  final outPath = '${dir.path}/Notes Website $stamp.zip';
  // Attachments are streamed from disk, so large files never have to fit in memory.
  final zip = ZipFileEncoder()..create(outPath);
  final added = <String>{};
  final used = <String>{};
  String slug(String s) {
    final base = s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    var name = base.isEmpty ? 'note' : (base.length > 60 ? base.substring(0, 60) : base);
    final stem = name;
    for (var i = 2; used.contains(name); i++) {
      name = '$stem-$i';
    }
    used.add(name);
    return name;
  }

  zip.addArchiveFile(ArchiveFile.string('style.css', _css));
  final groups = <String, List<(Note, String)>>{};
  for (final n in store.notesByRecent) {
    final page = 'notes/${slug(n.displayTitle)}.html';
    (groups[n.collectionId == null ? '' : store.pathLabel(n.collectionId!)] ??= []).add((n, page));

    final String body;
    if (n.locked) {
      body = '<p class="att">This note is locked. Its content isn\'t included in exports.</p>';
    } else {
      final included = <String>{};
      for (final b in n.blocks.where((b) => b.file != null && Attachments.exists(b.file))) {
        final path = 'attachments/${b.file}';
        if (added.add(path)) await zip.addFile(Attachments.file(b.file!), path, ZipFileEncoder.store);
        included.add(b.file!);
      }
      body = blocksToHtml(
        n.blocks,
        attachmentHref: (b) => b.file != null && included.contains(b.file) ? '../attachments/${b.file}' : null,
      );
    }
    zip.addArchiveFile(
      ArchiveFile.string(
        page,
        _page(
          n.displayTitle,
          '<p><a href="../index.html">← All notes</a></p>'
          '<h1 class="title">${n.emoji != null ? '${_esc(n.emoji!)} ' : ''}${_esc(n.displayTitle)}</h1>'
          '<div class="meta">${_esc(exportMeta(store, n))}</div>$body',
          back: '../',
        ),
      ),
    );
  }

  final keys = groups.keys.toList()..sort((a, b) => a.isEmpty ? 1 : (b.isEmpty ? -1 : a.compareTo(b)));
  final index = StringBuffer(
    '<h1 class="title">Notes</h1><div class="meta">Exported ${_esc(Fmt.longDate(DateTime.now()))}</div>',
  );
  for (final k in keys) {
    index.write('<h2 class="folder">${_esc(k.isEmpty ? 'No collection' : k)}</h2><ul class="index">');
    for (final (n, page) in groups[k]!) {
      index.write(
        '<li><a href="$page">${n.emoji != null ? '${_esc(n.emoji!)} ' : ''}${_esc(n.displayTitle)}</a>'
        '<div class="sub">${n.locked ? 'Locked' : _esc(n.preview)}</div></li>',
      );
    }
    index.write('</ul>');
  }
  zip.addArchiveFile(ArchiveFile.string('index.html', _page('Notes', index.toString())));
  await zip.close();
  return outPath;
}
