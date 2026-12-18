import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../core/haptics.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'block.dart';
import 'document_controller.dart';
import 'editor_actions.dart';
import 'media_blocks.dart';
import 'rich_text.dart';

/// Width of list markers and of one indentation level, so nested blocks line up with
/// their parent's text.
const indentUnit = 28.0;

/// All blocks of the document as a reorderable sliver.
class BlockListSliver extends StatelessWidget {
  const BlockListSliver({super.key, required this.doc, required this.readOnly});

  final DocumentController doc;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: doc,
      builder: (context, _) {
        final visible = doc.visibleBlocks;
        final numbers = doc.numbers;
        final c = context.colors;
        return SliverReorderableList(
          itemCount: visible.length,
          onReorderStart: (_) => Haptics.medium(),
          onReorderItem: (from, to) {
            Haptics.selection();
            doc.moveVisible(from, to);
          },
          proxyDecorator: (child, _, animation) => AnimatedBuilder(
            animation: animation,
            builder: (context, child) => Material(
              color: c.card,
              elevation: 10 * Curves.easeOut.transform(animation.value),
              shadowColor: Colors.black.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(10),
              child: child,
            ),
            child: child,
          ),
          itemBuilder: (context, i) {
            final b = visible[i];
            return BlockView(
              key: ValueKey(b.id),
              index: i,
              block: b,
              doc: doc,
              number: numbers[b.id] ?? 0,
              readOnly: readOnly,
            );
          },
        );
      },
    );
  }
}

/// Note typography and input preferences, provided by the note editor.
class EditorPrefs extends InheritedWidget {
  const EditorPrefs({
    super.key,
    required super.child,
    this.fontFamily,
    this.scale = 1,
    this.lineHeight = 1.5,
    this.spellCheck = true,
    this.smartPunctuation = true,
  });

  final String? fontFamily;
  final double scale;
  final double lineHeight;
  final bool spellCheck;
  final bool smartPunctuation;

  static EditorPrefs? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<EditorPrefs>();

  @override
  bool updateShouldNotify(EditorPrefs old) =>
      fontFamily != old.fontFamily ||
      scale != old.scale ||
      lineHeight != old.lineHeight ||
      spellCheck != old.spellCheck ||
      smartPunctuation != old.smartPunctuation;
}

/// Text style for a text block of [type], adjusted by the user's [EditorPrefs].
TextStyle blockTextStyle(BuildContext context, Block b) {
  final style = _baseBlockStyle(context, b);
  final p = EditorPrefs.maybeOf(context);
  if (p == null) return style;
  final isBody = !b.type.isHeading && b.type != BlockType.code;
  return style.copyWith(
    fontFamily: b.type == BlockType.code ? null : p.fontFamily,
    fontSize: style.fontSize! * p.scale,
    height: isBody ? p.lineHeight : style.height,
  );
}

TextStyle _baseBlockStyle(BuildContext context, Block b) {
  final c = context.colors;
  final base = switch (b.type) {
    BlockType.heading1 => AppType.title1.copyWith(height: 1.25),
    BlockType.heading2 => AppType.title2.copyWith(height: 1.3),
    BlockType.heading3 => AppType.title3.copyWith(height: 1.3),
    BlockType.code => const TextStyle(
      fontFamily: monoFamily,
      fontFamilyFallback: monoFallback,
      fontSize: 14,
      height: 1.5,
      letterSpacing: 0,
    ),
    BlockType.quote => AppType.body.copyWith(height: 1.5, fontSize: 18),
    _ => AppType.body.copyWith(height: 1.5),
  };
  final done = b.type == BlockType.todo && b.checked;
  return base.copyWith(
    color: done ? c.inkTertiary : c.ink,
    decoration: done ? TextDecoration.lineThrough : null,
    decorationColor: c.inkTertiary,
  );
}

String blockHint(BlockType t) => switch (t) {
  BlockType.paragraph => "Type '/' for commands",
  BlockType.heading1 => 'Heading 1',
  BlockType.heading2 => 'Heading 2',
  BlockType.heading3 => 'Heading 3',
  BlockType.bulleted || BlockType.numbered => 'List',
  BlockType.todo => 'To-do',
  BlockType.toggle => 'Toggle',
  BlockType.quote => 'Quote',
  BlockType.callout => 'Callout',
  BlockType.code => 'Code',
  _ => '',
};

double _topSpacing(BlockType t) => switch (t) {
  BlockType.heading1 => 18,
  BlockType.heading2 => 14,
  BlockType.heading3 => 10,
  BlockType.callout || BlockType.code || BlockType.table || BlockType.image => 8,
  _ => 2,
};

/// One block: drag handle gutter, indentation and the block's content.
class BlockView extends StatelessWidget {
  const BlockView({
    super.key,
    required this.index,
    required this.block,
    required this.doc,
    required this.number,
    required this.readOnly,
  });

  final int index;
  final Block block;
  final DocumentController doc;
  final int number;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final active = doc.focusedId == block.id || doc.selectedId == block.id;
    final content = block.type.isText
        ? _TextBlock(block: block, doc: doc, number: number, readOnly: readOnly)
        : MediaBlock(block: block, doc: doc, readOnly: readOnly, selected: doc.selectedId == block.id);

    // Align the handle with the first line of text.
    final firstLine = block.type.isText ? blockTextStyle(context, block) : null;
    final lineHeight = firstLine == null
        ? 24.0
        : MediaQuery.textScalerOf(context).scale(firstLine.fontSize!) * (firstLine.height ?? 1.3);
    final handleTop = block.type == BlockType.callout || block.type == BlockType.code
        ? 14.0
        : ((lineHeight - 24) / 2).clamp(0.0, 20.0);

    return Semantics(
      customSemanticsActions: readOnly
          ? null
          : {
              const CustomSemanticsAction(label: 'Move up'): () => doc.moveUp(block),
              const CustomSemanticsAction(label: 'Move down'): () => doc.moveDown(block),
              const CustomSemanticsAction(label: 'Block options'): () => showBlockMenu(context, doc, block),
            },
      child: Padding(
        padding: EdgeInsets.only(top: _topSpacing(block.type), bottom: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (readOnly)
              const SizedBox(width: 24)
            else
              Padding(
                padding: EdgeInsets.only(top: handleTop),
                child: _Handle(
                  index: index,
                  // Non-text blocks always show a faint handle so they can be moved and edited.
                  opacity: active ? 1 : (block.type.isText ? 0 : 0.35),
                  onTap: () => showBlockMenu(context, doc, block),
                ),
              ),
            SizedBox(width: block.indent * indentUnit),
            Expanded(child: content),
            const SizedBox(width: 20),
          ],
        ),
      ),
    );
  }
}

class _Handle extends StatelessWidget {
  const _Handle({required this.index, required this.opacity, required this.onTap});

  final int index;
  final double opacity;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: opacity == 0,
      child: AnimatedOpacity(
        opacity: opacity,
        duration: const Duration(milliseconds: 150),
        child: ReorderableDragStartListener(
          index: index,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              Haptics.light();
              onTap();
            },
            child: SizedBox(
              width: 24,
              height: 24,
              child: Icon(Icons.drag_indicator, size: 18, color: context.colors.inkTertiary),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Text blocks
// ---------------------------------------------------------------------------

class _TextBlock extends StatelessWidget {
  const _TextBlock({required this.block, required this.doc, required this.number, required this.readOnly});

  final Block block;
  final DocumentController doc;
  final int number;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final b = Theme.of(context).brightness;
    final style = blockTextStyle(context, block);
    final lineHeight = MediaQuery.textScalerOf(context).scale(style.fontSize!) * (style.height ?? 1.4);
    final field = readOnly
        ? ReadOnlyBlockText(block: block, style: style)
        : BlockTextField(block: block, doc: doc, style: style);

    Widget marker(Widget child, {double width = indentUnit}) => SizedBox(
      width: width,
      height: lineHeight,
      child: Center(child: child),
    );

    switch (block.type) {
      case BlockType.bulleted:
        final glyph = ['•', '◦', '▪', '•', '◦'][block.indent % 5];
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            marker(
              Text(
                glyph,
                style: style.copyWith(color: c.ink, decoration: TextDecoration.none, fontSize: 20, height: 1),
              ),
            ),
            Expanded(child: field),
          ],
        );

      case BlockType.numbered:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: indentUnit,
              child: Text(
                '$number.',
                style: style.copyWith(color: c.inkSecondary, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ),
            Expanded(child: field),
          ],
        );

      case BlockType.todo:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            marker(
              Semantics(
                checked: block.checked,
                label: block.checked ? 'Mark as not done' : 'Mark as done',
                button: true,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    block.checked ? Haptics.selection() : Haptics.medium();
                    doc.toggleChecked(block);
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: block.checked ? c.accent : Colors.transparent,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: block.checked ? c.accent : c.inkTertiary, width: 1.5),
                      ),
                      child: block.checked
                          ? Icon(CupertinoIcons.checkmark, size: 12, color: Theme.of(context).colorScheme.onPrimary)
                          : null,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(child: field),
          ],
        );

      case BlockType.toggle:
        final empty = !doc.hasChildren(block);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                marker(
                  Semantics(
                    label: block.collapsed ? 'Expand' : 'Collapse',
                    button: true,
                    excludeSemantics: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        Haptics.selection();
                        doc.toggleCollapsed(block);
                      },
                      child: SizedBox(
                        width: indentUnit,
                        height: lineHeight,
                        child: AnimatedRotation(
                          turns: block.collapsed ? 0 : 0.25,
                          duration: const Duration(milliseconds: 180),
                          child: Icon(CupertinoIcons.play_arrow_solid, size: 12, color: c.ink),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(child: field),
              ],
            ),
            if (!block.collapsed && empty && !readOnly)
              Padding(
                padding: const EdgeInsets.only(left: indentUnit, top: 2, bottom: 4),
                child: GestureDetector(
                  onTap: () => doc.insert(Block.text(BlockType.paragraph), afterId: block.id),
                  child: Text(
                    'Empty toggle. Tap to add a block.',
                    style: AppType.subhead.copyWith(color: c.inkTertiary),
                  ),
                ),
              ),
          ],
        );

      case BlockType.quote:
        return Container(
          padding: const EdgeInsets.only(left: 14),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: c.ink, width: 3)),
          ),
          child: field,
        );

      case BlockType.callout:
        final bg = TextPalette.at(block.colorIndex)?.background(b) ?? c.fill;
        return Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(AppRadius.tile)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: readOnly ? null : () => editCalloutStyle(context, doc, block),
                child: SizedBox(
                  height: lineHeight,
                  child: Center(
                    child: Text(
                      block.emoji ?? '💡',
                      style: const TextStyle(fontSize: 20),
                      semanticsLabel: 'Callout icon',
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: field),
            ],
          ),
        );

      case BlockType.code:
        return Container(
          decoration: BoxDecoration(
            color: c.fill,
            borderRadius: BorderRadius.circular(AppRadius.tile),
            border: Border.all(color: c.cardBorder, width: 0.5),
          ),
          padding: const EdgeInsets.fromLTRB(14, 6, 6, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  GestureDetector(
                    onTap: readOnly ? null : () => pickCodeLanguage(context, doc, block),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(block.language ?? 'Plain text', style: AppType.caption.copyWith(color: c.inkSecondary)),
                          if (!readOnly) const SizedBox(width: 4),
                          if (!readOnly) Icon(CupertinoIcons.chevron_down, size: 10, color: c.inkTertiary),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),
                  Semantics(
                    label: 'Copy code',
                    button: true,
                    excludeSemantics: true,
                    child: CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(36, 32),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: block.text.text));
                        Haptics.light();
                        showEditorToast(context, 'Code copied');
                      },
                      child: Icon(CupertinoIcons.doc_on_doc, size: 16, color: c.inkSecondary),
                    ),
                  ),
                ],
              ),
              field,
            ],
          ),
        );

      default:
        return field;
    }
  }
}

/// The editable text of a block.
class BlockTextField extends StatelessWidget {
  const BlockTextField({super.key, required this.block, required this.doc, required this.style});

  final Block block;
  final DocumentController doc;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final controller = doc.controllerFor(block);
    final node = doc.focusNodeFor(block);
    final code = block.type == BlockType.code;
    final onlyBlock = doc.blocks.length == 1;
    final showHint = block.isEmpty && (doc.focusedId == block.id || onlyBlock);

    return TextField(
      controller: controller,
      focusNode: node,
      maxLines: null,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      textCapitalization: code ? TextCapitalization.none : TextCapitalization.sentences,
      autocorrect: !code && (EditorPrefs.maybeOf(context)?.spellCheck ?? true),
      enableSuggestions: !code,
      spellCheckConfiguration: !code && (EditorPrefs.maybeOf(context)?.spellCheck ?? true)
          ? null
          : const SpellCheckConfiguration.disabled(),
      smartDashesType: code || !(EditorPrefs.maybeOf(context)?.smartPunctuation ?? true)
          ? SmartDashesType.disabled
          : SmartDashesType.enabled,
      smartQuotesType: code || !(EditorPrefs.maybeOf(context)?.smartPunctuation ?? true)
          ? SmartQuotesType.disabled
          : SmartQuotesType.enabled,
      style: style,
      cursorColor: c.accent,
      // Keep the caret clear of the formatting toolbar above the keyboard.
      scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
      decoration: InputDecoration.collapsed(
        hintText: showHint ? (onlyBlock && doc.focusedId != block.id ? 'Start writing…' : blockHint(block.type)) : null,
        hintStyle: style.copyWith(color: c.inkTertiary, decoration: TextDecoration.none),
      ),
      contextMenuBuilder: (context, state) {
        // Remember formatting on copy/cut so pasting inside the app keeps it.
        final items = [
          for (final item in state.contextMenuButtonItems)
            item.type == ContextMenuButtonType.copy || item.type == ContextMenuButtonType.cut
                ? item.copyWith(
                    onPressed: () {
                      controller.captureSelectionForClipboard();
                      item.onPressed?.call();
                    },
                  )
                : item,
        ];
        return AdaptiveTextSelectionToolbar.buttonItems(anchors: state.contextMenuAnchors, buttonItems: items);
      },
    );
  }
}

/// Read-only rendering used in preview mode. Links open when tapped.
class ReadOnlyBlockText extends StatelessWidget {
  const ReadOnlyBlockText({super.key, required this.block, required this.style});

  final Block block;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    if (block.text.isEmpty) return SizedBox(height: MediaQuery.textScalerOf(context).scale(style.fontSize!) * 1.4);
    return Text.rich(
      block.type.isRich
          ? richSpan(block.text, context, base: style, onLink: (url) => openExternalLink(context, url))
          : TextSpan(text: block.text.text, style: style),
    );
  }
}
