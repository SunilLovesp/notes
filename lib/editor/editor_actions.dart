import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/haptics.dart';
import '../services/attachments.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/emoji_picker.dart';
import 'block.dart';
import 'block_text_controller.dart';
import 'document_controller.dart';
import 'media_blocks.dart';
import 'rich_text.dart';

void showEditorToast(BuildContext context, String message) => showAppSnackBar(context, message);

/// Adds https:// when the user typed a bare domain.
String normalizeUrl(String raw) {
  final t = raw.trim();
  if (t.isEmpty) return t;
  if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(t)) return t;
  return 'https://$t';
}

Future<void> openExternalLink(BuildContext context, String url) async {
  final uri = Uri.tryParse(normalizeUrl(url));
  final ok = uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) showEditorToast(context, 'Couldn\'t open this link');
}

Future<void> openAttachment(BuildContext context, Block b) async {
  if (!Attachments.exists(b.file)) return;
  final result = await OpenFilex.open(Attachments.file(b.file!).path);
  if (result.type != ResultType.done && context.mounted) {
    showEditorToast(context, 'No app available to open this file');
  }
}

// ---------------------------------------------------------------------------
// Inserting blocks (insert menu and slash commands)
// ---------------------------------------------------------------------------

/// Creates a block of [type] at the current position. For the slash menu the typed "/query"
/// is removed first. Media types open a picker; cancelling leaves the document unchanged.
Future<void> runBlockCommand(
  BuildContext context,
  DocumentController doc,
  BlockType type, {
  bool fromSlash = false,
}) async {
  Haptics.light();
  final at = fromSlash ? doc.consumeSlash() : doc.activeBlock;

  if (type.isText) {
    if (at != null && at.type.isText && at.isEmpty) {
      doc.convert(at, type);
      doc.focus(at.id);
    } else {
      doc.insert(DocumentController.newBlock(type), afterId: at?.id);
    }
    return;
  }

  final Block? block;
  if (type == BlockType.image) {
    block = await pickImageBlock(context);
  } else if (type == BlockType.link) {
    block = await _askLinkBlock(context);
  } else if (type == BlockType.file || type == BlockType.audio) {
    block = await _pickFileBlock(type == BlockType.audio ? FileType.audio : FileType.any, type);
  } else {
    block = DocumentController.newBlock(type);
  }
  if (block == null) {
    doc.restoreFocus();
    return;
  }
  if (at != null) {
    doc.insertOrReplace(at, block);
  } else {
    doc.insert(block);
  }
}

Future<Block?> pickImageBlock(BuildContext context) async {
  final source = await showCupertinoModalPopup<String>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: const Text('Add image'),
      actions: [
        CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, 'library'), child: const Text('Photo Library')),
        CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, 'camera'), child: const Text('Take Photo')),
        CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, 'files'), child: const Text('Choose File')),
      ],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
    ),
  );
  if (source == null) return null;
  try {
    XFile? picked;
    if (source == 'files') {
      final files = await FilePicker.pickFiles(type: FileType.image);
      picked = files.isEmpty ? null : files.first.xFile;
    } else {
      picked = await ImagePicker().pickImage(
        source: source == 'camera' ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 2600,
        imageQuality: 88,
      );
    }
    if (picked == null) return null;
    final stored = await Attachments.import(picked);
    return Block(type: BlockType.image, file: stored.name, fileName: picked.name, fileSize: stored.size);
  } on PlatformException catch (e) {
    if (context.mounted) {
      showEditorToast(context, e.code == 'camera_access_denied' ? 'Camera access is off' : 'Couldn\'t add the image');
    }
    return null;
  }
}

Future<Block?> _pickFileBlock(FileType fileType, BlockType blockType) async {
  final files = await FilePicker.pickFiles(type: fileType);
  if (files.isEmpty) return null;
  final f = files.first;
  final stored = await Attachments.import(f.xFile, originalName: f.name);
  return Block(type: blockType, file: stored.name, fileName: f.name, fileSize: stored.size);
}

Future<Block?> _askLinkBlock(BuildContext context, {Block? existing}) async {
  final r = await askLink(
    context,
    title: existing == null ? 'Add link' : 'Edit link',
    url: existing?.url,
    label: existing?.text.text,
    withLabel: true,
  );
  if (r == null) return null;
  return Block(type: BlockType.link, url: r.url, text: RichContent.plain(r.label ?? ''));
}

/// Asks for a URL (and optionally a display title).
Future<({String url, String? label})?> askLink(
  BuildContext context, {
  required String title,
  String? url,
  String? label,
  bool withLabel = false,
}) async {
  final urlCtl = TextEditingController(text: url);
  final labelCtl = TextEditingController(text: label);
  final ok = await showCupertinoDialog<bool>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: Text(title),
      content: Column(
        children: [
          const SizedBox(height: 12),
          CupertinoTextField(
            controller: urlCtl,
            autofocus: true,
            placeholder: 'https://example.com',
            keyboardType: TextInputType.url,
            autocorrect: false,
            textCapitalization: TextCapitalization.none,
          ),
          if (withLabel) ...[
            const SizedBox(height: 8),
            CupertinoTextField(controller: labelCtl, placeholder: 'Title (optional)'),
          ],
        ],
      ),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Done'),
        ),
      ],
    ),
  );
  final u = normalizeUrl(urlCtl.text);
  final l = labelCtl.text.trim();
  urlCtl.dispose();
  labelCtl.dispose();
  if (ok != true || u.isEmpty) return null;
  return (url: u, label: l.isEmpty ? null : l);
}

/// Inline link on the selection (or edits the link under the caret).
Future<void> editInlineLink(BuildContext context, DocumentController doc, BlockTextController c) async {
  final existing = c.linkAtCaret;
  final sel = c.contentSelection;
  final r = await askLink(
    context,
    title: existing == null ? 'Add link' : 'Edit link',
    url: existing?.url,
    withLabel: sel.isCollapsed && existing == null,
  );
  if (r == null) {
    doc.restoreFocus();
    return;
  }
  if (existing != null) {
    c.setLink(r.url, start: existing.start, end: existing.end);
  } else if (!sel.isCollapsed) {
    c.setLink(r.url, start: sel.start, end: sel.end);
  } else {
    // Nothing selected: insert the title (or URL) as linked text at the caret.
    final text = r.label ?? r.url;
    final linked = RichContent.plain(text, InlineStyle(link: r.url));
    final content = c.content;
    final next = content.slice(0, sel.start) + linked + content.slice(sel.start);
    final before = content;
    c.setContent(next, selection: TextSelection.collapsed(offset: sel.start + text.length));
    c.host.onFormatChanged(c, before);
  }
  doc.restoreFocus();
}

// ---------------------------------------------------------------------------
// Sheets
// ---------------------------------------------------------------------------

/// The block insertion menu: every block type, grouped and searchable.
Future<void> showInsertSheet(BuildContext context, DocumentController doc) async {
  final type = await showAppSheet<BlockType>(
    context,
    expand: true,
    builder: (_) => const _BlockPicker(title: 'Insert block'),
  );
  if (type == null) {
    doc.restoreFocus();
    return;
  }
  if (context.mounted) await runBlockCommand(context, doc, type);
}

Future<void> showTurnIntoSheet(BuildContext context, DocumentController doc, Block b) async {
  final type = await showAppSheet<BlockType>(
    context,
    expand: true,
    builder: (_) => _BlockPicker(title: 'Turn into', onlyText: true, current: b.type),
  );
  if (type != null) doc.convert(b, type);
  doc.focus(b.id, selection: doc.controllerOf(b.id)?.contentSelection);
}

class _BlockPicker extends StatefulWidget {
  const _BlockPicker({required this.title, this.onlyText = false, this.current});

  final String title;
  final bool onlyText;
  final BlockType? current;

  @override
  State<_BlockPicker> createState() => _BlockPickerState();
}

class _BlockPickerState extends State<_BlockPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final types = BlockType.values.where((t) => (!widget.onlyText || t.isText) && t.matches(_query)).toList();
    final groups = {
      BlockGroup.basic: 'Basic',
      BlockGroup.lists: 'Lists',
      BlockGroup.media: 'Media',
      BlockGroup.advanced: 'Advanced',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 10),
          child: Text(widget.title, style: AppType.title2.copyWith(color: c.ink)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 8),
          child: CupertinoSearchTextField(
            placeholder: 'Search blocks',
            backgroundColor: c.fill,
            style: AppType.body.copyWith(color: c.ink),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              for (final g in groups.entries)
                if (types.any((t) => t.group == g.key)) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpace.page, 16, AppSpace.page, 6),
                    child: Text(g.value.toUpperCase(), style: AppType.overline.copyWith(color: c.inkTertiary)),
                  ),
                  for (final t in types.where((t) => t.group == g.key))
                    BlockTypeRow(type: t, selected: t == widget.current, onTap: () => Navigator.pop(context, t)),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

class BlockTypeRow extends StatelessWidget {
  const BlockTypeRow({super.key, required this.type, required this.onTap, this.selected = false, this.compact = false});

  final BlockType type;
  final VoidCallback onTap;
  final bool selected;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      label: '${type.label}. ${type.description}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        highlightColor: c.fill,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpace.page, vertical: compact ? 6 : 8),
          child: Row(
            children: [
              Container(
                width: compact ? 34 : 40,
                height: compact ? 34 : 40,
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: c.cardBorder),
                ),
                child: Icon(type.icon, size: 18, color: c.ink),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      type.label,
                      style: AppType.callout.copyWith(color: c.ink, fontWeight: FontWeight.w500),
                    ),
                    if (!compact) Text(type.description, style: AppType.footnote.copyWith(color: c.inkSecondary)),
                  ],
                ),
              ),
              if (selected) Icon(CupertinoIcons.checkmark_alt, color: c.accent, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

/// Long-press / handle menu for a block.
Future<void> showBlockMenu(BuildContext context, DocumentController doc, Block b) async {
  final i = doc.indexOfId(b.id);
  if (i < 0) return;
  final vis = doc.visibleBlocks;
  final vi = vis.indexOf(b);
  final actions = <(String, VoidCallback, bool)>[
    if (b.type.isText) ('Turn into…', () => showTurnIntoSheet(context, doc, b), false),
    if (b.type == BlockType.callout) ('Change icon and color', () => editCalloutStyle(context, doc, b), false),
    if (b.type == BlockType.code) ('Language…', () => pickCodeLanguage(context, doc, b), false),
    if (b.type == BlockType.link) ...[
      ('Open link', () => openExternalLink(context, b.url ?? ''), false),
      (
        'Edit link',
        () async {
          final nb = await _askLinkBlock(context, existing: b);
          if (nb == null) return;
          doc.update(
            b,
            (x) => x
              ..url = nb.url
              ..text = nb.text,
          );
        },
        false,
      ),
    ],
    if (b.type == BlockType.date) ('Change date', () => pickBlockDate(context, doc, b), false),
    if (b.type == BlockType.image) ('View full screen', () => openImageViewer(context, b), false),
    if (b.type == BlockType.file || b.type == BlockType.audio) ('Open with…', () => openAttachment(context, b), false),
    ('Duplicate', () => doc.duplicate(b), false),
    ('Copy', () => _copyBlock(context, b), false),
    (
      'Cut',
      () {
        _copyBlock(context, b);
        doc.delete(b);
      },
      false,
    ),
    if (vi > 0) ('Move up', () => doc.moveUp(b), false),
    if (vi >= 0 && doc.subtreeEnd(i) < doc.blocks.length) ('Move down', () => doc.moveDown(b), false),
    if (doc.canIndent(b)) ('Indent', () => doc.indent(b), false),
    if (b.indent > 0) ('Outdent', () => doc.outdent(b), false),
    (
      'Delete',
      () {
        Haptics.heavy();
        doc.delete(b);
      },
      true,
    ),
  ];
  await showCupertinoModalPopup<void>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: Text(b.type.label),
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

void _copyBlock(BuildContext context, Block b) {
  Clipboard.setData(ClipboardData(text: blocksToMarkdown([b])));
  RichClipboard.content = b.type.isRich ? b.text : null;
  Haptics.light();
  showEditorToast(context, 'Copied');
}

Future<void> editCalloutStyle(BuildContext context, DocumentController doc, Block b) async {
  final choice = await showCupertinoModalPopup<String>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: const Text('Callout'),
      actions: [
        CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, 'icon'), child: const Text('Change icon')),
        CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, 'color'), child: const Text('Change color')),
      ],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
    ),
  );
  if (!context.mounted) return;
  if (choice == 'icon') {
    final e = await pickEmoji(context);
    if (e != null && e.isNotEmpty) doc.update(b, (x) => x.emoji = e);
  } else if (choice == 'color') {
    final idx = await showAppSheet<int>(context, builder: (ctx) => const _ColorPicker(title: 'Callout color'));
    if (idx != null) doc.update(b, (x) => x.colorIndex = idx < 0 ? null : idx);
  }
}

class _ColorPicker extends StatelessWidget {
  const _ColorPicker({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final br = Theme.of(context).brightness;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: AppType.title3.copyWith(color: c.ink)),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _Swatch(color: c.fill, label: 'Default', onTap: () => Navigator.pop(context, -1)),
                for (final (i, p) in TextPalette.colors.indexed)
                  _Swatch(color: p.background(br), label: p.name, onTap: () => Navigator.pop(context, i)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.label, required this.onTap});
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: context.colors.cardBorder),
        ),
      ),
    ),
  );
}

const codeLanguages = [
  'Plain text',
  'Bash',
  'C',
  'C++',
  'C#',
  'CSS',
  'Dart',
  'Go',
  'HTML',
  'Java',
  'JavaScript',
  'JSON',
  'Kotlin',
  'Markdown',
  'PHP',
  'Python',
  'Ruby',
  'Rust',
  'SQL',
  'Swift',
  'TypeScript',
  'YAML',
];

Future<void> pickCodeLanguage(BuildContext context, DocumentController doc, Block b) async {
  final c = context.colors;
  final lang = await showAppSheet<String>(
    context,
    expand: true,
    builder: (ctx) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 8),
          child: Text('Language', style: AppType.title2.copyWith(color: c.ink)),
        ),
        Expanded(
          child: ListView(
            children: [
              for (final l in codeLanguages)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
                  title: Text(l, style: AppType.body.copyWith(color: c.ink)),
                  trailing: (b.language ?? 'Plain text') == l
                      ? Icon(CupertinoIcons.checkmark_alt, color: c.accent)
                      : null,
                  onTap: () => Navigator.pop(ctx, l),
                ),
            ],
          ),
        ),
      ],
    ),
  );
  if (lang != null) doc.update(b, (x) => x.language = lang == 'Plain text' ? null : lang);
}

Future<void> pickBlockDate(BuildContext context, DocumentController doc, Block b) async {
  var value = b.date ?? DateTime.now();
  var includeTime = b.includeTime;
  final c = context.colors;
  final ok = await showCupertinoModalPopup<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => Container(
        height: 380,
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Row(
                children: [
                  CupertinoButton(child: const Text('Cancel'), onPressed: () => Navigator.pop(ctx, false)),
                  const Spacer(),
                  CupertinoButton(
                    child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w600)),
                    onPressed: () => Navigator.pop(ctx, true),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('Include time', style: AppType.body.copyWith(color: c.ink)),
                    ),
                    CupertinoSwitch(
                      value: includeTime,
                      activeTrackColor: c.accent,
                      onChanged: (v) => setLocal(() => includeTime = v),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: CupertinoDatePicker(
                  key: ValueKey(includeTime),
                  mode: includeTime ? CupertinoDatePickerMode.dateAndTime : CupertinoDatePickerMode.date,
                  initialDateTime: value,
                  onDateTimeChanged: (d) {
                    Haptics.selection();
                    value = d;
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (ok != true) return;
  doc.update(
    b,
    (x) => x
      ..date = value
      ..includeTime = includeTime,
  );
}
