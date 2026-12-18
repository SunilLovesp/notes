import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../core/haptics.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'block.dart';
import 'block_text_controller.dart';
import 'document_controller.dart';
import 'editor_actions.dart';
import 'rich_text.dart';

/// Toolbar that sits above the keyboard while a text block is being edited.
/// Shows the slash-command menu or the formatting panel above its main row.
class EditorToolbar extends StatefulWidget {
  const EditorToolbar({super.key, required this.doc});

  final DocumentController doc;

  @override
  State<EditorToolbar> createState() => _EditorToolbarState();
}

class _EditorToolbarState extends State<EditorToolbar> {
  bool _formatOpen = false;

  DocumentController get doc => widget.doc;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: Listenable.merge([doc, doc.history]),
      builder: (context, _) {
        final block = doc.focusedBlock;
        final controller = doc.controllerOf(block?.id);
        if (block == null || controller == null) return const SizedBox.shrink();
        final slashOpen = doc.slash != null && doc.slash!.blockId == block.id;

        return TextFieldTapRegion(
          // Taps here count as "inside" the text field, so it keeps focus and selection.
          child: Container(
            decoration: BoxDecoration(
              color: c.background,
              border: Border(top: BorderSide(color: c.separator, width: 0.5)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.bottomCenter,
                    child: slashOpen
                        ? _SlashPanel(doc: doc)
                        : _formatOpen && block.type.isRich
                        ? _FormatPanel(doc: doc, controller: controller)
                        : const SizedBox(width: double.infinity),
                  ),
                  _MainRow(
                    doc: doc,
                    block: block,
                    formatOpen: _formatOpen,
                    onToggleFormat: () {
                      Haptics.selection();
                      setState(() => _formatOpen = !_formatOpen);
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.icon, required this.label, this.onTap, this.active = false, this.text});

  final IconData? icon;
  final String? text;
  final String label;
  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = onTap == null ? c.inkTertiary.withValues(alpha: 0.5) : (active ? c.accent : c.ink);
    return Semantics(
      button: true,
      label: label,
      selected: active,
      enabled: onTap != null,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap == null
            ? null
            : () {
                Haptics.selection();
                onTap!();
              },
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 36,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active ? c.accentSoft : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: icon != null
                ? Icon(icon, size: 20, color: color)
                : Text(text!, textScaler: TextScaler.noScaling, style: _textButtonStyle(text!, color)),
          ),
        ),
      ),
    );
  }

  TextStyle _textButtonStyle(String t, Color color) => switch (t) {
    'B' => TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: color),
    'I' => TextStyle(fontStyle: FontStyle.italic, fontWeight: FontWeight.w500, fontSize: 17, color: color),
    'U' => TextStyle(decoration: TextDecoration.underline, fontSize: 17, color: color, decorationColor: color),
    'S' => TextStyle(decoration: TextDecoration.lineThrough, fontSize: 17, color: color, decorationColor: color),
    _ => TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: color),
  };
}

class _MainRow extends StatelessWidget {
  const _MainRow({required this.doc, required this.block, required this.formatOpen, required this.onToggleFormat});

  final DocumentController doc;
  final Block block;
  final bool formatOpen;
  final VoidCallback onToggleFormat;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: Row(
        children: [
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              children: [
                _ToolButton(
                  icon: CupertinoIcons.plus_circle,
                  label: 'Insert block',
                  onTap: () => showInsertSheet(context, doc),
                ),
                _ToolButton(
                  icon: null,
                  text: 'Aa',
                  label: 'Text formatting',
                  active: formatOpen,
                  onTap: block.type.isRich ? onToggleFormat : null,
                ),
                _ToolButton(
                  icon: CupertinoIcons.arrow_2_squarepath,
                  label: 'Turn into',
                  onTap: () => showTurnIntoSheet(context, doc, block),
                ),
                _ToolButton(
                  icon: CupertinoIcons.checkmark_square,
                  label: block.type == BlockType.todo ? 'Turn into text' : 'Turn into checklist',
                  active: block.type == BlockType.todo,
                  onTap: () => doc.convert(block, block.type == BlockType.todo ? BlockType.paragraph : BlockType.todo),
                ),
                _ToolButton(
                  icon: CupertinoIcons.increase_indent,
                  label: 'Indent',
                  onTap: doc.canIndent(block) ? () => doc.indent(block) : null,
                ),
                _ToolButton(
                  icon: CupertinoIcons.decrease_indent,
                  label: 'Outdent',
                  onTap: block.indent > 0 ? () => doc.outdent(block) : null,
                ),
                _ToolButton(icon: CupertinoIcons.arrow_uturn_left, label: 'Undo', onTap: doc.canUndo ? doc.undo : null),
                _ToolButton(
                  icon: CupertinoIcons.arrow_uturn_right,
                  label: 'Redo',
                  onTap: doc.canRedo ? doc.redo : null,
                ),
                _ToolButton(
                  icon: Icons.drag_indicator,
                  label: 'Block options',
                  onTap: () => showBlockMenu(context, doc, block),
                ),
              ],
            ),
          ),
          Container(width: 0.5, height: 24, color: context.colors.separator),
          _ToolButton(
            icon: CupertinoIcons.keyboard_chevron_compact_down,
            label: 'Hide keyboard',
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _FormatPanel extends StatelessWidget {
  const _FormatPanel({required this.doc, required this.controller});

  final DocumentController doc;
  final BlockTextController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final br = Theme.of(context).brightness;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final s = controller.activeStyle;
        final link = controller.linkAtCaret;
        Widget fmt(String t, InlineFormat f, String label) =>
            _ToolButton(icon: null, text: t, label: label, active: s.has(f), onTap: () => controller.toggleFormat(f));

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  fmt('B', InlineFormat.bold, 'Bold'),
                  fmt('I', InlineFormat.italic, 'Italic'),
                  fmt('U', InlineFormat.underline, 'Underline'),
                  fmt('S', InlineFormat.strike, 'Strikethrough'),
                  _ToolButton(
                    icon: CupertinoIcons.chevron_left_slash_chevron_right,
                    label: 'Inline code',
                    active: s.code,
                    onTap: () => controller.toggleFormat(InlineFormat.code),
                  ),
                  _ToolButton(
                    icon: CupertinoIcons.link,
                    label: link != null ? 'Edit link' : 'Add link',
                    active: link != null,
                    onTap: () => editInlineLink(context, doc, controller),
                  ),
                  _ToolButton(icon: CupertinoIcons.clear, label: 'Clear formatting', onTap: controller.clearFormatting),
                ],
              ),
              if (link != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
                  child: Row(
                    children: [
                      Icon(CupertinoIcons.link, size: 14, color: c.inkTertiary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          link.url,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.footnote.copyWith(color: c.inkSecondary),
                        ),
                      ),
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(44, 30),
                        onPressed: () => openExternalLink(context, link.url),
                        child: Text(
                          'Open',
                          style: AppType.footnote.copyWith(color: c.accent, fontWeight: FontWeight.w600),
                        ),
                      ),
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(44, 30),
                        onPressed: () => controller.setLink(null, start: link.start, end: link.end),
                        child: Text('Remove', style: AppType.footnote.copyWith(color: c.inkSecondary)),
                      ),
                    ],
                  ),
                ),
              _SwatchRow(
                label: 'Color',
                selected: s.color,
                onSelect: controller.setColor,
                swatch: (i) => Text(
                  'A',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: i == null ? c.ink : TextPalette.colors[i].text(br),
                  ),
                ),
              ),
              _SwatchRow(
                label: 'Highlight',
                selected: s.highlight,
                onSelect: controller.setHighlight,
                swatch: (i) => Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: i == null ? Colors.transparent : TextPalette.colors[i].background(br),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: c.cardBorder),
                  ),
                  child: i == null ? Icon(CupertinoIcons.slash_circle, size: 14, color: c.inkTertiary) : null,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SwatchRow extends StatelessWidget {
  const _SwatchRow({required this.label, required this.selected, required this.onSelect, required this.swatch});

  final String label;
  final int? selected;
  final ValueChanged<int?> onSelect;
  final Widget Function(int? index) swatch;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final options = <int?>[null, ...List.generate(TextPalette.colors.length, (i) => i)];
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          SizedBox(
            width: 72,
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(label, style: AppType.footnote.copyWith(color: c.inkSecondary)),
              ),
            ),
          ),
          for (final i in options)
            Semantics(
              button: true,
              selected: selected == i,
              label: '$label ${i == null ? 'default' : TextPalette.colors[i].name}',
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () {
                  Haptics.selection();
                  onSelect(i);
                },
                child: Container(
                  width: 40,
                  height: 40,
                  margin: const EdgeInsets.symmetric(horizontal: 1, vertical: 2),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: selected == i ? c.accent : Colors.transparent, width: 1.5),
                  ),
                  child: swatch(i),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SlashPanel extends StatelessWidget {
  const _SlashPanel({required this.doc});

  final DocumentController doc;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final results = doc.slashResults;
    final q = doc.slash?.query ?? '';
    return Container(
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.3),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 10, 8, 2),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      results.isEmpty ? 'No matching blocks' : (q.isEmpty ? 'BLOCKS' : 'MATCHING "${q.toUpperCase()}"'),
                      style: AppType.overline.copyWith(color: c.inkTertiary),
                    ),
                  ),
                ),
                Semantics(
                  label: 'Close commands',
                  button: true,
                  excludeSemantics: true,
                  child: CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(36, 28),
                    onPressed: doc.closeSlash,
                    child: Icon(CupertinoIcons.xmark, size: 14, color: c.inkTertiary),
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: Material(
              type: MaterialType.transparency,
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 4),
                children: [
                  for (final t in results)
                    BlockTypeRow(
                      type: t,
                      compact: true,
                      onTap: () => runBlockCommand(context, doc, t, fromSlash: true),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
