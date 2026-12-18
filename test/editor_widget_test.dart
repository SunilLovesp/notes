import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notes/app.dart';
import 'package:notes/app_providers.dart';
import 'package:notes/security/authenticator.dart';
import 'package:notes/security/secure_store.dart';
import 'package:notes/editor/block.dart';
import 'package:notes/editor/rich_text.dart';
import 'package:notes/models/models.dart';
import 'package:notes/state/settings_store.dart';
import 'package:notes/state/workspace_storage.dart';
import 'package:notes/state/workspace_store.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

late MemoryWorkspaceStorage storage;
late WorkspaceStore store;

Future<Note> openEditor(WidgetTester tester, {List<Block>? blocks, String title = 'Doc', double textScale = 1}) async {
  tester.view.physicalSize = const Size(1179, 2556);
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  SharedPreferences.setMockInitialValues({'onboardingComplete': true});
  final prefs = await SharedPreferences.getInstance();
  storage = MemoryWorkspaceStorage();
  store = WorkspaceStore(storage);
  final note = store.createNote(title: title);
  note.replaceContent(blocks ?? [Block.text(BlockType.paragraph, 'First line')]);
  store.flush();
  await tester.pumpWidget(
    MultiProvider(
      providers: appProviders(
        settings: SettingsStore(prefs),
        workspace: store,
        secure: MemorySecureStore(),
        authenticator: FakeAuthenticator(),
      ),
      child: const NotesApp(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(of: find.byType(CupertinoTabBar), matching: find.text('Notes')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(title).first);
  await tester.pumpAndSettle();
  return note;
}

/// The TextField of the block with the given text.
Finder blockField(String text) =>
    find.byWidgetPredicate((w) => w is TextField && (w.controller?.text.contains(text) ?? false));

Map<String, Object?> savedNote(String id) {
  final j = jsonDecode(storage.data!) as Map<String, Object?>;
  return (j['notes'] as List).cast<Map<String, Object?>>().firstWhere((n) => n['id'] == id);
}

void main() {
  testWidgets('typing, Enter and leaving the editor saves the content', (tester) async {
    final note = await openEditor(tester);
    await tester.tap(blockField('First line'));
    await tester.pump();
    await tester.enterText(blockField('First line'), 'First line edited\nSecond');
    await tester.pumpAndSettle();
    expect(note.blocks.map((b) => b.text.text), ['First line edited', 'Second']);

    // Leaving the screen writes immediately.
    final writes = storage.writes;
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(storage.writes, greaterThan(writes));
    final saved = savedNote(note.id)['blocks'] as List;
    expect(saved.length, 2);
    expect(RichContent.fromJson((saved.first as Map)['text']).text, 'First line edited');
  });

  testWidgets('backgrounding the app saves pending edits immediately', (tester) async {
    final note = await openEditor(tester);
    await tester.enterText(blockField('First line'), 'Unsaved draft');
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    final saved = savedNote(note.id)['blocks'] as List;
    expect(RichContent.fromJson((saved.first as Map)['text']).text, 'Unsaved draft');
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pumpAndSettle();
  });

  testWidgets('slash menu converts a block', (tester) async {
    final note = await openEditor(tester, blocks: [Block.text(BlockType.paragraph)]);
    final field = find.byType(TextField).at(1); // 0 is the title
    await tester.tap(field);
    await tester.pump();
    await tester.enterText(field, '/');
    await tester.pumpAndSettle();
    expect(find.text('BLOCKS'), findsOneWidget);
    await tester.enterText(field, '/check');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Checklist'));
    await tester.pumpAndSettle();
    expect(note.blocks.first.type, BlockType.todo);
    expect(note.blocks.first.text.text, '');
    await tester.pump(const Duration(seconds: 3)); // let the full save run
  });

  testWidgets('formatting toolbar bolds and colors the selection; undo reverts', (tester) async {
    final note = await openEditor(tester, blocks: [Block.text(BlockType.paragraph, 'Make this bold')]);
    final field = blockField('Make this bold');
    await tester.tap(field);
    await tester.pump();
    final ctl = tester.widget<TextField>(field).controller!;
    ctl.selection = const TextSelection(baseOffset: 1, extentOffset: 5); // "Make" (after the sentinel)
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Text formatting'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Bold'));
    await tester.tap(find.bySemanticsLabel('Color Blue'));
    await tester.pump();
    final st = note.blocks.first.text.styles;
    expect(st.sublist(0, 4).every((s) => s.bold && s.color == 5), isTrue);
    expect(st[5].bold, isFalse);

    await tester.tap(find.bySemanticsLabel('Undo'));
    await tester.pump();
    expect(note.blocks.first.text.styles.sublist(0, 4).every((s) => s.bold && s.color == null), isTrue);
    await tester.tap(find.bySemanticsLabel('Undo'));
    await tester.pump();
    expect(note.blocks.first.text.styles.every((s) => !s.bold), isTrue);
    await tester.pump(const Duration(milliseconds: 400)); // the note is journaled quickly…
    expect(storage.journal, contains('Make this bold'));
    await tester.pump(const Duration(seconds: 3)); // …and the whole workspace saved after a pause
    expect(storage.data, contains('Make this bold'));
    expect(storage.journal, isNull);
  });

  testWidgets('preview mode renders read-only blocks', (tester) async {
    await openEditor(
      tester,
      blocks: [
        Block.text(BlockType.heading1, 'Heading'),
        Block(
          type: BlockType.paragraph,
          text: RichContent.plain('A link', const InlineStyle(link: 'https://example.com')),
        ),
      ],
    );
    expect(find.byType(TextField), findsNWidgets(3));
    await tester.tap(find.bySemanticsLabel('Preview'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Heading'), findsOneWidget);
    expect(find.textContaining('Links open when tapped'), findsOneWidget);
  });

  for (final scale in [1.0, 1.8]) {
    testWidgets('every block type renders at text scale $scale', (tester) async {
      await openEditor(
        tester,
        textScale: scale,
        blocks: [
          Block.text(BlockType.heading1, 'Heading one'),
          Block.text(BlockType.heading2, 'Heading two'),
          Block.text(BlockType.heading3, 'Heading three'),
          Block.text(
            BlockType.paragraph,
            'Paragraph with some longer text that should wrap onto several lines nicely.',
          ),
          Block.text(BlockType.bulleted, 'Bullet'),
          Block.text(BlockType.bulleted, 'Nested bullet')..indent = 1,
          Block.text(BlockType.numbered, 'One'),
          Block.text(BlockType.numbered, 'Two'),
          Block.text(BlockType.todo, 'Done task')..checked = true,
          Block.text(BlockType.toggle, 'Toggle'),
          Block.text(BlockType.paragraph, 'Inside toggle')..indent = 1,
          Block.text(BlockType.quote, 'A quote'),
          Block(type: BlockType.callout, emoji: '💡', text: RichContent.plain('Callout text'), colorIndex: 3),
          Block(type: BlockType.divider),
          Block(type: BlockType.code, text: RichContent.plain('void main() {\n  print(1);\n}'), language: 'Dart'),
          Block.table(rows: 3, cols: 4)
            ..rows = [
              ['Name', 'Qty', 'Price', 'Note'],
              ['Apple', '2', '1.20', ''],
              ['Pear', '1', '0.90', 'ripe'],
            ],
          Block(type: BlockType.link, url: 'https://flutter.dev', text: RichContent.plain('Flutter')),
          Block(type: BlockType.date, date: DateTime(2026, 12, 18, 9, 30), includeTime: true),
          Block(type: BlockType.image, file: 'missing.png'),
          Block(type: BlockType.file, file: 'missing.pdf', fileName: 'Report.pdf', fileSize: 120000),
          Block(type: BlockType.audio, file: 'missing.m4a', fileName: 'Voice memo.m4a'),
        ],
      );
      final scrollable = find.byType(Scrollable).first;
      for (var i = 0; i < 15; i++) {
        await tester.drag(scrollable, const Offset(0, -400), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.bySemanticsLabel('Preview'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 15; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, 400), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
