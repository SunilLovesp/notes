import 'dart:io';
import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../core/haptics.dart';
import '../services/attachments.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'block.dart';
import 'document_controller.dart';
import 'editor_actions.dart';

/// Renders blocks that aren't plain text fields.
class MediaBlock extends StatelessWidget {
  const MediaBlock({super.key, required this.block, required this.doc, required this.readOnly, required this.selected});

  final Block block;
  final DocumentController doc;
  final bool readOnly;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final child = switch (block.type) {
      BlockType.divider => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: readOnly ? null : () => doc.select(block.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Container(height: 1, color: c.separator),
        ),
      ),
      BlockType.image => _ImageBlock(block: block, doc: doc, readOnly: readOnly),
      BlockType.file => _FileBlock(block: block),
      BlockType.audio => _AudioBlock(key: ValueKey(block.file), block: block),
      BlockType.link => _LinkBlock(block: block),
      BlockType.date => _DateBlock(block: block, doc: doc, readOnly: readOnly),
      BlockType.table => TableBlock(block: block, doc: doc, readOnly: readOnly),
      _ => const SizedBox.shrink(),
    };
    return GestureDetector(
      onLongPress: readOnly
          ? null
          : () {
              Haptics.medium();
              showBlockMenu(context, doc, block);
            },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.tile + 2),
          border: Border.all(color: selected ? c.accent : Colors.transparent, width: 1.5),
        ),
        child: child,
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.onTap, this.semanticLabel});

  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: onTap != null,
      label: semanticLabel,
      child: GestureDetector(
        onTap: onTap == null
            ? null
            : () {
                Haptics.light();
                onTap!();
              },
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.background,
            borderRadius: BorderRadius.circular(AppRadius.tile),
            border: Border.all(color: c.cardBorder),
          ),
          child: child,
        ),
      ),
    );
  }
}

Widget _iconTile(BuildContext context, IconData icon, Color tint) => Container(
  width: 40,
  height: 40,
  decoration: BoxDecoration(color: tint.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
  child: Icon(icon, size: 20, color: tint),
);

class _Missing extends StatelessWidget {
  const _Missing(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => _Card(
    semanticLabel: '$label unavailable',
    child: Row(
      children: [
        _iconTile(context, CupertinoIcons.exclamationmark_triangle, context.colors.inkTertiary),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            '$label unavailable on this device',
            style: AppType.subhead.copyWith(color: context.colors.inkSecondary),
          ),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// Image
// ---------------------------------------------------------------------------

class _ImageBlock extends StatefulWidget {
  const _ImageBlock({required this.block, required this.doc, required this.readOnly});

  final Block block;
  final DocumentController doc;
  final bool readOnly;

  @override
  State<_ImageBlock> createState() => _ImageBlockState();
}

class _ImageBlockState extends State<_ImageBlock> {
  late final _caption = TextEditingController(text: widget.block.caption);

  @override
  void didUpdateWidget(_ImageBlock old) {
    super.didUpdateWidget(old);
    // Undo/redo may change the caption underneath us.
    if ((widget.block.caption ?? '') != _caption.text) _caption.text = widget.block.caption ?? '';
  }

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final b = widget.block;
    if (!Attachments.exists(b.file)) return const _Missing('Image');
    final file = Attachments.file(b.file!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          image: true,
          label: b.caption?.isNotEmpty == true ? b.caption : 'Image',
          hint: 'Double tap to view full screen',
          child: GestureDetector(
            onTap: () => openImageViewer(context, b),
            child: Hero(
              tag: 'image-${b.id}',
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.tile),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 440),
                  child: Image.file(
                    file,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    cacheWidth: (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context)).round(),
                    errorBuilder: (_, _, _) => const _Missing('Image'),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (!widget.readOnly || (b.caption ?? '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 2),
            child: widget.readOnly
                ? Text(b.caption!, style: AppType.footnote.copyWith(color: c.inkSecondary))
                : TextField(
                    controller: _caption,
                    maxLines: null,
                    style: AppType.footnote.copyWith(color: c.inkSecondary),
                    decoration: InputDecoration.collapsed(
                      hintText: 'Add a caption',
                      hintStyle: AppType.footnote.copyWith(color: c.inkTertiary),
                    ),
                    onChanged: (v) => widget.doc.update(b, (x) => x.caption = v, group: 'caption:${b.id}'),
                  ),
          ),
      ],
    );
  }
}

void openImageViewer(BuildContext context, Block b) {
  Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder(
      opaque: false,
      barrierColor: Colors.black,
      pageBuilder: (_, _, _) => _ImageViewer(block: b),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ),
  );
}

class _ImageViewer extends StatelessWidget {
  const _ImageViewer({required this.block});
  final Block block;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              maxScale: 5,
              child: Center(
                child: Hero(
                  tag: 'image-${block.id}',
                  // Decoded at up to twice the screen's pixel width: sharp when zoomed in, without
                  // holding a full-resolution camera photo (≈200 MB) in memory.
                  child: Image.file(
                    Attachments.file(block.file!),
                    cacheWidth: (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context) * 2).round(),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Semantics(
                label: 'Close',
                button: true,
                excludeSemantics: true,
                child: CupertinoButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Icon(CupertinoIcons.xmark_circle_fill, color: Colors.white70, size: 32),
                ),
              ),
            ),
          ),
          if ((block.caption ?? '').isNotEmpty)
            SafeArea(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(block.caption!, style: AppType.subhead.copyWith(color: Colors.white70)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// File
// ---------------------------------------------------------------------------

class _FileBlock extends StatefulWidget {
  const _FileBlock({required this.block});
  final Block block;

  @override
  State<_FileBlock> createState() => _FileBlockState();
}

class _FileBlockState extends State<_FileBlock> {
  // Quick Look thumbnail (first page of a PDF, a document's cover…), cached next to the file.
  late Future<String?> _thumb = Attachments.thumbnailFor(widget.block);

  @override
  void didUpdateWidget(_FileBlock old) {
    super.didUpdateWidget(old);
    if (old.block.file != widget.block.file) _thumb = Attachments.thumbnailFor(widget.block);
  }

  @override
  Widget build(BuildContext context) {
    final block = widget.block;
    final c = context.colors;
    if (!Attachments.exists(block.file)) return const _Missing('File');
    final name = block.fileName ?? 'File';
    final ext = name.contains('.') ? name.split('.').last.toUpperCase() : 'FILE';
    return _Card(
      semanticLabel: 'File $name, ${Attachments.formatSize(block.fileSize)}. Opens the file',
      onTap: () => openAttachment(context, block),
      child: Column(
        children: [
          FutureBuilder<String?>(
            future: _thumb,
            builder: (context, snap) => snap.data == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        color: c.fill,
                        height: 180,
                        width: double.infinity,
                        alignment: Alignment.center,
                        child: Image.file(File(snap.data!), fit: BoxFit.contain),
                      ),
                    ),
                  ),
          ),
          Row(
            children: [
              _iconTile(context, CupertinoIcons.doc_fill, c.blue),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.headline.copyWith(color: c.ink, fontSize: 15),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$ext · ${Attachments.formatSize(block.fileSize)}',
                      style: AppType.footnote.copyWith(color: c.inkSecondary),
                    ),
                  ],
                ),
              ),
              Icon(CupertinoIcons.eye, size: 18, color: c.inkTertiary),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Audio
// ---------------------------------------------------------------------------

class _AudioBlock extends StatefulWidget {
  const _AudioBlock({super.key, required this.block});
  final Block block;

  @override
  State<_AudioBlock> createState() => _AudioBlockState();
}

class _AudioBlockState extends State<_AudioBlock> {
  AudioPlayer? _player;
  final _subs = <StreamSubscription<Object?>>[];
  Duration _position = Duration.zero;
  Duration? _duration;
  bool _playing = false;

  Future<AudioPlayer> _ensurePlayer() async {
    if (_player != null) return _player!;
    final p = AudioPlayer();
    _subs.addAll([
      p.onPositionChanged.listen((d) => mounted ? setState(() => _position = d) : null),
      p.onDurationChanged.listen((d) => mounted ? setState(() => _duration = d) : null),
      p.onPlayerStateChanged.listen((s) => mounted ? setState(() => _playing = s == PlayerState.playing) : null),
      p.onPlayerComplete.listen((_) => mounted ? setState(() => _position = Duration.zero) : null),
    ]);
    await p.setSource(DeviceFileSource(Attachments.file(widget.block.file!).path));
    _player = p;
    return p;
  }

  Future<void> _toggle() async {
    Haptics.light();
    final p = await _ensurePlayer();
    _playing ? await p.pause() : await p.resume();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player?.dispose();
    super.dispose();
  }

  String _fmt(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (!Attachments.exists(widget.block.file)) return const _Missing('Audio');
    final total = _duration ?? Duration.zero;
    final progress = total.inMilliseconds == 0 ? 0.0 : _position.inMilliseconds / total.inMilliseconds;
    return _Card(
      child: Row(
        children: [
          Semantics(
            label: _playing ? 'Pause' : 'Play',
            button: true,
            excludeSemantics: true,
            child: GestureDetector(
              onTap: _toggle,
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
                child: Icon(
                  _playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
                  color: Theme.of(context).colorScheme.onPrimary,
                  size: 18,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.block.fileName ?? 'Audio',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.headline.copyWith(color: c.ink, fontSize: 15),
                ),
                const SizedBox(height: 6),
                GestureDetector(
                  onHorizontalDragUpdate: (d) => _seek(context, d.localPosition.dx),
                  onTapDown: (d) => _seek(context, d.localPosition.dx),
                  child: Semantics(
                    slider: true,
                    value: '${_fmt(_position)} of ${_fmt(total)}',
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: progress.clamp(0, 1),
                        minHeight: 4,
                        color: c.accent,
                        backgroundColor: c.fill,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_fmt(_position)} / ${_duration == null ? '–:––' : _fmt(total)}',
                  style: AppType.caption.copyWith(
                    color: c.inkTertiary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _seek(BuildContext context, double dx) async {
    final box = context.findRenderObject() as RenderBox?;
    final total = _duration;
    if (box == null || total == null) return;
    // The bar spans the card minus the play button and padding.
    final width = box.size.width - 24 - 52;
    final f = (dx / width).clamp(0.0, 1.0);
    final p = await _ensurePlayer();
    await p.seek(total * f);
  }
}

// ---------------------------------------------------------------------------
// Link
// ---------------------------------------------------------------------------

class _LinkBlock extends StatelessWidget {
  const _LinkBlock({required this.block});
  final Block block;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final url = block.url ?? '';
    final host = Uri.tryParse(url)?.host ?? url;
    final title = block.text.text.trim().isEmpty ? host : block.text.text.trim();
    return _Card(
      semanticLabel: 'Link $title. Opens $host',
      onTap: () => openExternalLink(context, url),
      child: Row(
        children: [
          _iconTile(context, CupertinoIcons.link, c.accent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.headline.copyWith(color: c.ink, fontSize: 15),
                ),
                const SizedBox(height: 2),
                Text(
                  url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.footnote.copyWith(color: c.inkSecondary),
                ),
              ],
            ),
          ),
          Icon(CupertinoIcons.arrow_up_right, size: 16, color: c.inkTertiary),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Date
// ---------------------------------------------------------------------------

class _DateBlock extends StatelessWidget {
  const _DateBlock({required this.block, required this.doc, required this.readOnly});

  final Block block;
  final DocumentController doc;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        button: !readOnly,
        label: 'Date ${formatBlockDate(block)}${readOnly ? '' : '. Change'}',
        excludeSemantics: true,
        child: GestureDetector(
          onTap: readOnly ? null : () => pickBlockDate(context, doc, block),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(AppRadius.chip)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(CupertinoIcons.calendar, size: 16, color: c.accent),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    formatBlockDate(block),
                    style: AppType.subhead.copyWith(color: c.accent, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Table
// ---------------------------------------------------------------------------

class TableBlock extends StatefulWidget {
  const TableBlock({super.key, required this.block, required this.doc, required this.readOnly});

  final Block block;
  final DocumentController doc;
  final bool readOnly;

  @override
  State<TableBlock> createState() => _TableBlockState();
}

class _TableBlockState extends State<TableBlock> {
  late List<List<TextEditingController>> _cells;
  (int, int)? _focused;

  List<List<String>> get _rows => widget.block.rows ??= [
    ['', ''],
  ];

  @override
  void initState() {
    super.initState();
    _cells = _build();
  }

  List<List<TextEditingController>> _build() => [
    for (final r in _rows) [for (final v in r) TextEditingController(text: v)],
  ];

  @override
  void didUpdateWidget(TableBlock old) {
    super.didUpdateWidget(old);
    _sync();
  }

  /// Keeps cell controllers in step with the block after undo/redo or row/column edits.
  void _sync() {
    final rows = _rows;
    final sameShape = rows.length == _cells.length && rows.indexed.every((e) => e.$2.length == _cells[e.$1].length);
    if (!sameShape) {
      for (final r in _cells) {
        for (final cc in r) {
          cc.dispose();
        }
      }
      _cells = _build();
      return;
    }
    for (var r = 0; r < rows.length; r++) {
      for (var col = 0; col < rows[r].length; col++) {
        if (_cells[r][col].text != rows[r][col]) _cells[r][col].text = rows[r][col];
      }
    }
  }

  @override
  void dispose() {
    for (final r in _cells) {
      for (final cc in r) {
        cc.dispose();
      }
    }
    super.dispose();
  }

  static void _addColumn(List<List<String>> rows) {
    for (final row in rows) {
      row.add('');
    }
  }

  void _edit(void Function(List<List<String>> rows) f) {
    Haptics.selection();
    widget.doc.update(widget.block, (b) => f(b.rows!));
    setState(_sync);
  }

  Future<void> _menu() async {
    final f = _focused;
    final rows = _rows;
    final cols = rows.isEmpty ? 0 : rows.first.length;
    final actions = <(String, VoidCallback, bool)>[
      ('Add row', () => _edit((r) => r.add(List.filled(cols, ''))), false),
      ('Add column', () => _edit(_addColumn), false),
      (
        widget.block.headerRow ? 'Turn off header row' : 'Turn on header row',
        () => widget.doc.update(widget.block, (b) => b.headerRow = !b.headerRow),
        false,
      ),
      if (f != null && rows.length > 1) ('Delete row ${f.$1 + 1}', () => _edit((r) => r.removeAt(f.$1)), true),
      if (f != null && cols > 1)
        (
          'Delete column ${f.$2 + 1}',
          () => _edit((r) {
            for (final row in r) {
              row.removeAt(f.$2);
            }
          }),
          true,
        ),
    ];
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Table'),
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

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final rows = _rows;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    final colWidth = 132.0 * scale;
    final b = widget.block;

    Widget cell(int r, int col) {
      final header = b.headerRow && r == 0;
      final style = AppType.subhead.copyWith(color: c.ink, fontWeight: header ? FontWeight.w600 : null);
      return Container(
        color: header ? c.fill : null,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        child: widget.readOnly
            ? Text(rows[r][col], style: style)
            : Focus(
                onFocusChange: (has) =>
                    setState(() => _focused = has ? (r, col) : (_focused == (r, col) ? null : _focused)),
                child: TextField(
                  controller: _cells[r][col],
                  maxLines: null,
                  style: style,
                  decoration: InputDecoration.collapsed(
                    hintText: header ? 'Header' : '',
                    hintStyle: style.copyWith(color: c.inkTertiary),
                  ),
                  onChanged: (v) => widget.doc.update(b, (x) => x.rows![r][col] = v, group: 'cell:${b.id}:$r:$col'),
                ),
              ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: FixedColumnWidth(colWidth),
            border: TableBorder.all(color: c.cardBorder, borderRadius: BorderRadius.circular(AppRadius.chip)),
            children: [
              for (var r = 0; r < rows.length; r++)
                TableRow(children: [for (var col = 0; col < rows[r].length; col++) cell(r, col)]),
            ],
          ),
        ),
        if (!widget.readOnly)
          Row(
            children: [
              CupertinoButton(
                padding: const EdgeInsets.only(right: 12),
                minimumSize: const Size(44, 36),
                onPressed: () => _edit((r) => r.add(List.filled(r.isEmpty ? 1 : r.first.length, ''))),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(CupertinoIcons.plus, size: 14, color: c.inkSecondary),
                    const SizedBox(width: 4),
                    Text('Row', style: AppType.footnote.copyWith(color: c.inkSecondary)),
                  ],
                ),
              ),
              CupertinoButton(
                padding: const EdgeInsets.only(right: 12),
                minimumSize: const Size(44, 36),
                onPressed: () => _edit(_addColumn),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(CupertinoIcons.plus, size: 14, color: c.inkSecondary),
                    const SizedBox(width: 4),
                    Text('Column', style: AppType.footnote.copyWith(color: c.inkSecondary)),
                  ],
                ),
              ),
              const Spacer(),
              Semantics(
                label: 'Table options',
                button: true,
                excludeSemantics: true,
                child: CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 36),
                  onPressed: _menu,
                  child: Icon(CupertinoIcons.ellipsis, size: 18, color: c.inkSecondary),
                ),
              ),
            ],
          ),
      ],
    );
  }
}
