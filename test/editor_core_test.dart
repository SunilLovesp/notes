import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notes/editor/block.dart';
import 'package:notes/editor/block_text_controller.dart';
import 'package:notes/editor/document_controller.dart';
import 'package:notes/editor/rich_text.dart';

/// Simulates the platform sending a new editing value (what typing does).
void type(BlockTextController c, String newPlain, {int? caret}) {
  c.value = TextEditingValue(
    text: sentinel + newPlain,
    selection: TextSelection.collapsed(offset: (caret ?? newPlain.length) + 1),
  );
}

void backspaceAtStart(BlockTextController c) {
  c.value = TextEditingValue(text: c.text.substring(1), selection: const TextSelection.collapsed(offset: 0));
}

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Block> blocks;
  late DocumentController doc;
  late int saves;

  setUp(() {
    saves = 0;
    blocks = [Block.text(BlockType.paragraph, 'Hello')];
    doc = DocumentController(blocks, onChanged: () => saves++);
  });

  BlockTextController ctl(int i) => doc.controllerFor(blocks[i]);

  test('typing updates the block and triggers a save', () {
    type(ctl(0), 'Hello world');
    expect(blocks[0].text.text, 'Hello world');
    expect(saves, greaterThan(0));
  });

  test('bold toggle applies to the next typed characters only', () {
    final c = ctl(0);
    c.toggleFormat(InlineFormat.bold);
    type(c, 'Hello!!');
    expect(blocks[0].text.styles.sublist(0, 5).every((s) => !s.bold), isTrue);
    expect(blocks[0].text.styles.sublist(5).every((s) => s.bold), isTrue);
  });

  test('formatting a selection and color/highlight', () {
    final c = ctl(0);
    c.contentSelection = const TextSelection(baseOffset: 0, extentOffset: 4);
    c.toggleFormat(InlineFormat.italic);
    c.setColor(2);
    c.setHighlight(3);
    final st = blocks[0].text.styles;
    expect(st.sublist(0, 4).every((s) => s.italic && s.color == 2 && s.highlight == 3), isTrue);
    expect(st[4].italic, isFalse);
    // Serialisation round-trip keeps formatting.
    expect(RichContent.fromJson(blocks[0].text.toJson()), blocks[0].text);
  });

  test('Enter splits; Enter in a list continues the list; empty item exits', () {
    blocks[0].type = BlockType.bulleted;
    final c = ctl(0);
    type(c, 'Hel\nlo', caret: 4);
    expect(blocks.map((b) => b.text.text), ['Hel', 'lo']);
    expect(blocks[1].type, BlockType.bulleted);
    final c2 = ctl(1);
    c2.setContent(RichContent.empty);
    blocks[1].text = RichContent.empty;
    type(c2, '\n', caret: 1);
    expect(blocks.length, 2);
    expect(blocks[1].type, BlockType.paragraph);
  });

  test('Enter at end of a heading creates a paragraph', () {
    blocks[0].type = BlockType.heading1;
    type(ctl(0), 'Hello\n', caret: 6);
    expect(blocks.map((b) => b.type), [BlockType.heading1, BlockType.paragraph]);
  });

  test('Backspace at start merges into previous block', () async {
    blocks.add(Block.text(BlockType.paragraph, ' world'));
    backspaceAtStart(ctl(1));
    await settle();
    expect(blocks.map((b) => b.text.text), ['Hello world']);
  });

  test('Backspace at start of a list item turns it into text first', () async {
    blocks.add(Block.text(BlockType.todo, 'Task'));
    backspaceAtStart(ctl(1));
    await settle();
    expect(blocks[1].type, BlockType.paragraph);
    expect(blocks.length, 2);
  });

  test('multi-line paste becomes blocks with Markdown prefixes', () {
    type(ctl(0), 'Hello\n# Title\n- item\n[x] done', caret: 26);
    expect(blocks.map((b) => b.type), [BlockType.paragraph, BlockType.heading1, BlockType.bulleted, BlockType.todo]);
    expect(blocks[3].checked, isTrue);
    expect(blocks[1].text.text, 'Title');
  });

  test('markdown shortcuts convert paragraphs', () {
    final c = ctl(0);
    c.setContent(RichContent.empty);
    blocks[0].text = RichContent.empty;
    type(c, '#', caret: 1);
    type(c, '# ', caret: 2);
    expect(blocks[0].type, BlockType.heading1);
    expect(blocks[0].text.text, '');
  });

  test('slash command opens, filters and is consumed', () {
    final c = ctl(0);
    type(c, 'Hello ');
    type(c, 'Hello /');
    expect(doc.slash, isNotNull);
    type(c, 'Hello /t');
    type(c, 'Hello /to');
    type(c, 'Hello /tod');
    expect(doc.slashResults, contains(BlockType.todo));
    final b = doc.consumeSlash();
    expect(b!.text.text, 'Hello ');
    expect(doc.slash, isNull);
  });

  test('undo and redo restore text and structure', () {
    type(ctl(0), 'Hello\nWorld', caret: 6);
    expect(blocks.length, 2);
    doc.undo();
    expect(blocks.map((b) => b.text.text), ['Hello']);
    doc.redo();
    expect(blocks.map((b) => b.text.text), ['Hello', 'World']);
  });

  test('typing is grouped into one undo step', () {
    final c = ctl(0);
    type(c, 'Hello ');
    type(c, 'Hello w');
    type(c, 'Hello wo');
    doc.undo();
    expect(blocks[0].text.text, 'Hello');
  });

  test('moving a toggle moves its children', () {
    blocks
      ..clear()
      ..addAll([
        Block.text(BlockType.paragraph, 'A'),
        Block.text(BlockType.toggle, 'T')..collapsed = true,
        Block.text(BlockType.paragraph, 'child')..indent = 1,
        Block.text(BlockType.paragraph, 'B'),
      ]);
    expect(doc.visibleBlocks.map((b) => b.text.text), ['A', 'T', 'B']);
    doc.moveVisible(1, 0);
    expect(blocks.map((b) => b.text.text), ['T', 'child', 'A', 'B']);
    doc.moveDown(blocks[0]);
    expect(blocks.map((b) => b.text.text), ['A', 'T', 'child', 'B']);
  });

  test('markdown round trip and legacy body parsing', () {
    final parsed = parseMarkdown('# Goals\n- Ship\n  - Nested\n1. One\n2. Two\n```dart\nmain() {}\n```\n---\n> Quote');
    expect(parsed.map((b) => b.type), [
      BlockType.heading1,
      BlockType.bulleted,
      BlockType.bulleted,
      BlockType.numbered,
      BlockType.numbered,
      BlockType.code,
      BlockType.divider,
      BlockType.quote,
    ]);
    expect(parsed[2].indent, 1);
    expect(parsed[5].language, 'dart');
    expect(blocksToMarkdown(parsed), contains('2. Two'));
  });

  test('word and character counts', () {
    blocks.add(
      Block.table(rows: 1, cols: 2)
        ..rows = [
          ['a b', 'c'],
        ],
    );
    expect(doc.wordCount, 4);
    expect(doc.characterCountNoSpaces, 8);
  });
}
