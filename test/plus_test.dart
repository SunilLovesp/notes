import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notes/app.dart';
import 'package:notes/app_providers.dart';
import 'package:notes/editor/block.dart';
import 'package:notes/editor/document_controller.dart';
import 'package:notes/editor/rich_text.dart';
import 'package:notes/features/search/search_engine.dart';
import 'package:notes/features/search/search_screen.dart';
import 'package:notes/features/search/smart_lists.dart';
import 'package:notes/models/models.dart';
import 'package:notes/premium/plus.dart';
import 'package:notes/security/authenticator.dart';
import 'package:notes/security/secure_store.dart';
import 'package:notes/services/note_export.dart';
import 'package:notes/state/settings_store.dart';
import 'package:notes/state/templates.dart';
import 'package:notes/state/version_history.dart';
import 'package:notes/state/workspace_storage.dart';
import 'package:notes/state/workspace_store.dart';
import 'package:notes/theme/app_colors.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const yearly = 'com.sunillovesp.notes.plus.yearly';
const lifetime = 'com.sunillovesp.notes.plus.lifetime';

void main() {
  group('PlusStore', () {
    late SharedPreferences prefs;
    late FakeStoreBackend backend;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      backend = FakeStoreBackend();
    });

    test('starts free; a purchase unlocks Plus and is remembered offline', () async {
      final plus = PlusStore(prefs, backend);
      await plus.refresh();
      expect(plus.isPlus, isFalse);

      await plus.loadProducts();
      expect(plus.products.map((p) => p.id), [yearly, 'com.sunillovesp.notes.plus.monthly', lifetime]);
      expect(await plus.buy(plus.products.first), isNull);
      expect(plus.isPlus, isTrue);
      expect(plus.planLabel, contains('Subscription'));

      // Next launch with no network: the cached expiry still applies.
      backend.offline = true;
      final relaunch = PlusStore(prefs, backend);
      await relaunch.refresh();
      expect(relaunch.isPlus, isTrue);
    });

    test('cancelled, pending and failed purchases', () async {
      final plus = PlusStore(prefs, backend);
      await plus.loadProducts();
      backend.nextResult = 'cancelled';
      expect(await plus.buy(plus.products.first), '');
      backend.nextResult = 'pending';
      expect(await plus.buy(plus.products.first), contains('approval'));
      backend.nextResult = 'failed';
      expect(await plus.buy(plus.products.first), contains('haven\'t been charged'));
      expect(plus.isPlus, isFalse);
    });

    test('lifetime never lapses; a lapsed subscription ends Plus after the grace period', () async {
      backend.owned.add((id: yearly, expires: DateTime.now().subtract(const Duration(days: 1))));
      final plus = PlusStore(prefs, backend);
      await plus.refresh();
      expect(plus.isPlus, isTrue, reason: 'within the 3-day grace period');

      backend.owned
        ..clear()
        ..add((id: yearly, expires: DateTime.now().subtract(const Duration(days: 10))));
      await plus.refresh();
      expect(plus.isPlus, isFalse);

      backend.owned.add((id: lifetime, expires: null));
      await plus.refresh();
      expect(plus.isPlus, isTrue);
      expect(plus.planLabel, 'Lifetime');
    });

    test('restore and changes from outside the app (Family Sharing, refunds)', () async {
      final plus = PlusStore(prefs, backend);
      expect(await plus.restore(), contains('No previous purchases'));
      backend.owned.add((id: lifetime, expires: null));
      expect(await plus.restore(), 'Notes Plus restored.');
      expect(plus.isPlus, isTrue);

      backend.owned.clear();
      backend.simulateExternalChange();
      await Future<void>.delayed(Duration.zero);
      expect(plus.isPlus, isFalse);

      backend.offline = true;
      expect(await plus.restore(), contains('Couldn\'t reach'));
    });

    test('ignores products that are not Notes Plus', () async {
      backend.owned.add((id: 'com.example.other', expires: null));
      final plus = PlusStore(prefs, backend);
      await plus.refresh();
      expect(plus.isPlus, isFalse);
    });
  });

  group('Plus appearance falls back without Plus', () {
    test('fonts, tones and accents', () async {
      SharedPreferences.setMockInitialValues({});
      final s = SettingsStore(await SharedPreferences.getInstance());
      s.setCustomization(font: EditorFont.serif);
      expect(s.effectiveFont(false), EditorFont.system);
      expect(s.effectiveFont(true), EditorFont.serif);
      expect(s.editorFont, EditorFont.serif, reason: 'the choice is kept for when Plus returns');
      expect(ThemeTone.warm.plus, isFalse);
      expect(ThemeTone.values.where((t) => t.plus), hasLength(3));
      expect(AccentColor.values.where((a) => !a.plus), [AccentColor.sage, AccentColor.blue, AccentColor.charcoal]);
    });

    test('only built-in advanced templates are Plus', () {
      expect(builtInTemplates.where((t) => t.premium).map((t) => t.name), [
        'Project Planner',
        'Weekly Planner',
        'Study Notes',
        'Travel Planner',
        'Habit Tracker',
      ]);
      final store = WorkspaceStore(MemoryWorkspaceStorage())..seedStarterContent();
      final mine = store.saveAsTemplate(store.notes.first, name: 'Mine', emoji: '📄', description: '');
      expect(mine.premium, isFalse);
    });
  });

  group('Version history', () {
    late DateTime now;
    late MemoryWorkspaceStorage storage;
    late VersionHistory history;
    late WorkspaceStore store;
    late Note note;

    setUp(() {
      now = DateTime(2026, 3, 1, 9);
      storage = MemoryWorkspaceStorage();
      history = VersionHistory(storage, clock: () => now);
      store = WorkspaceStore(MemoryWorkspaceStorage(), history: history)..seedStarterContent();
      note = store.notes.first;
    });

    test('records only when content changed, and periodically while editing', () {
      expect(history.record(note), isTrue);
      expect(history.record(note), isFalse, reason: 'unchanged');
      note.blocks.add(Block.text(BlockType.paragraph, 'More'));
      expect(history.record(note, periodic: true), isFalse, reason: 'too soon');
      now = now.add(VersionHistory.interval);
      expect(history.record(note, periodic: true), isTrue);
      expect(history.versionsOf(note.id), hasLength(2));
      expect(history.versionsOf(note.id).first.blocks.last.text.text, 'More', reason: 'newest first');
    });

    test('persists, caps per note and expires old versions', () {
      for (var i = 0; i < VersionHistory.maxPerNote + 5; i++) {
        note.title = 'v$i';
        now = now.add(const Duration(minutes: 1));
        history.record(note);
      }
      expect(history.versionsOf(note.id), hasLength(VersionHistory.maxPerNote));
      expect(history.versionsOf(note.id).first.title, 'v${VersionHistory.maxPerNote + 4}');

      final reloaded = VersionHistory(storage, clock: () => now);
      expect(reloaded.versionsOf(note.id), hasLength(VersionHistory.maxPerNote));

      now = now.add(VersionHistory.keepFor + const Duration(days: 1));
      note.title = 'much later';
      history.record(note);
      expect(history.versionsOf(note.id).map((v) => v.title), [
        'much later',
        'v${VersionHistory.maxPerNote + 4}',
        'v${VersionHistory.maxPerNote + 3}',
      ], reason: 'expired versions go, but the most recent few are kept');
    });

    test('locking a note or deleting it forever removes its history; locked notes are never recorded', () {
      history.record(note);
      store.lockNote(note, Uint8List(32), keepOpen: true);
      expect(history.versionsOf(note.id), isEmpty);
      note.title = 'secret';
      expect(history.record(note), isFalse);
      expect(storage.data, isNot(contains('secret')));

      final other = store.notes[1];
      history.record(other);
      store.deleteNotesPermanently([other]);
      expect(history.versionsOf(other.id), isEmpty);
    });

    test('restoring a version is one undoable step; restoring as a copy makes a new note', () {
      final original = note.blocks.map((b) => b.text.text).toList();
      history.record(note);
      final doc = DocumentController(note.blocks, onChanged: () {});
      note.blocks
        ..clear()
        ..add(Block.text(BlockType.paragraph, 'rewritten'));
      final v = history.versionsOf(note.id).first;
      doc.replaceAll(v.blocks);
      expect(note.blocks.map((b) => b.text.text), original);
      doc.undo();
      expect(note.blocks.map((b) => b.text.text), ['rewritten']);
      doc.dispose();

      final copy = store.restoreVersionAsCopy(note, v);
      expect(copy.title, endsWith('(restored)'));
      expect(copy.blocks.map((b) => b.text.text), original);
      expect(copy.blocks.first.id, isNot(v.blocks.first.id));
    });
  });

  group('Smart lists', () {
    test('saved, persisted, synced and never delete notes', () {
      final storage = MemoryWorkspaceStorage();
      final store = WorkspaceStore(storage)..seedStarterContent();
      final notesBefore = store.notes.length;
      final s = store.addSavedSearch(
        SavedSearch(name: ' Work ', query: 'tag:work', types: ['note'], date: 'week', pinned: true),
      );
      expect(s.name, 'Work');
      store.flush();
      final reloaded = WorkspaceStore(storage);
      expect(reloaded.savedSearches.single.query, 'tag:work');
      final o = optionsOf(reloaded.savedSearches.single);
      expect(o.types, {SearchType.note});
      expect(o.date, DateRange.week);
      expect(o.pinned, isTrue);
      expect(describeSmartList(s), 'tag:work · Notes · Past 7 days · Pinned');

      expect(store.syncEntities().keys, contains('search:${s.id}'));
      final other = WorkspaceStore(MemoryWorkspaceStorage());
      other.applySyncEntity('search:${s.id}', s.toJson());
      expect(other.savedSearches.single.name, 'Work');

      final undo = store.deleteSavedSearch(s);
      expect(store.savedSearches, isEmpty);
      expect(store.notes.length, notesBefore);
      undo();
      expect(store.savedSearches, [s]);
    });
  });

  group('Advanced export', () {
    Note sample() => Note(
      id: 'n1',
      title: 'Trip ✈️ plan',
      blocks: [
        Block.text(BlockType.heading1, 'Packing 🧳'),
        Block(
          type: BlockType.paragraph,
          text: RichContent('Bold and <tag>', [
            for (var i = 0; i < 4; i++) const InlineStyle(bold: true),
            for (var i = 4; i < 14; i++) InlineStyle.plain,
          ]),
        ),
        Block.text(BlockType.numbered, 'One'),
        Block.text(BlockType.numbered, 'Two'),
        Block(type: BlockType.todo, text: RichContent.plain('Passport'), checked: true),
        Block.table(rows: 2, cols: 2)..rows![0][0] = 'Day',
        Block.text(BlockType.code, 'print("hi")'),
        Block(type: BlockType.divider),
        Block(type: BlockType.link, url: 'https://example.com'),
      ],
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    test('PDF', () async {
      final fonts = await PdfFonts.load(loader: (p) async => ByteData.sublistView(File(p).readAsBytesSync()));
      final bytes = await buildNotePdf(sample(), meta: 'Travel', fonts: fonts);
      expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
      expect(bytes.length, greaterThan(2000));
      expect(pdfSafe('Hi 👋🏽 there ✈️'), 'Hi  there ');
    });

    test('HTML escapes text and keeps structure', () {
      final html = blocksToHtml(sample().blocks);
      expect(html, contains('<h1>Packing 🧳</h1>'));
      expect(html, contains('<strong>Bold</strong> and &lt;tag&gt;'));
      expect(html, contains('<span class="m">2.</span>'));
      expect(html, contains('checked'));
      expect(html, contains('<th>Day</th>'));
      expect(html, contains('print(&quot;hi&quot;)'));
      expect(html, contains('href="https://example.com"'));
    });

    test('HTML zip export has an index and a page per note; locked notes have no content', () async {
      final store = WorkspaceStore(MemoryWorkspaceStorage())..seedStarterContent();
      final secret = store.notes.first;
      final secretText = secret.body.split('\n').firstWhere((l) => l.trim().length > 8);
      store.lockNote(secret, Uint8List(32));
      final dir = await Directory.systemTemp.createTemp('html-test');
      addTearDown(() => dir.delete(recursive: true));
      final path = await exportHtmlZip(store, outDir: dir);
      final bytes = await File(path).readAsBytes();
      final text = latin1.decode(bytes);
      expect(text, contains('index.html'));
      expect(text, contains('style.css'));
      expect(text, isNot(contains(secretText)));
    });
  });

  group('screens', () {
    late WorkspaceStore store;
    late SettingsStore settings;
    late PlusStore plus;

    Future<void> pump(WidgetTester tester, {double scale = 1}) async {
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      SharedPreferences.setMockInitialValues({'onboardingComplete': true});
      final prefs = await SharedPreferences.getInstance();
      settings = SettingsStore(prefs);
      plus = PlusStore(prefs, FakeStoreBackend());
      store = WorkspaceStore(MemoryWorkspaceStorage())..seedStarterContent();
      store.setNoteTags(store.notes.first, [store.createTag('work').id]);
      await tester.pumpWidget(
        MultiProvider(
          providers: appProviders(
            settings: settings,
            workspace: store,
            secure: MemorySecureStore(),
            authenticator: FakeAuthenticator(),
            plus: plus,
          ),
          child: const NotesApp(),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tab(WidgetTester tester, String name) async {
      await tester.tap(find.descendant(of: find.byType(CupertinoTabBar), matching: find.text(name)));
      await tester.pumpAndSettle();
    }

    Future<void> scrollTo(WidgetTester tester, Finder f) async {
      for (var i = 0; i < 25 && (f.hitTestable().evaluate().isEmpty || tester.getCenter(f.first).dy > 760); i++) {
        await tester.drag(
          find.byType(CustomScrollView).hitTestable().first,
          const Offset(0, -200),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
      }
    }

    testWidgets('free users write notes without ever seeing the paywall; Plus widgets stay hidden', (tester) async {
      await pump(tester);
      final before = store.notes.length;
      await tester.tap(find.bySemanticsLabel('New note').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Free note');
      await tester.pumpAndSettle();
      expect(find.text('Not now'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(store.notes.length, before + 1);

      await scrollTo(tester, find.text('Customize dashboard'));
      expect(find.text('Writing stats'), findsNothing);
      expect(find.text('Rediscover'), findsNothing);

      plus.setDebugUnlock(true);
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('Writing stats'));
      expect(find.text('Writing stats'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Plus themes ask first, then apply', (tester) async {
      await pump(tester);
      await tab(tester, 'Settings');
      await tester.tap(find.text('Themes'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Sepia tone'));
      await tester.pumpAndSettle();
      expect(find.text('Not now'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(settings.tone, ThemeTone.warm);

      await tester.tap(find.bySemanticsLabel(RegExp('^Plum accent')));
      await tester.pumpAndSettle();
      expect(find.text('Not now'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(settings.accent, AccentColor.sage);

      // Free accents never ask.
      await tester.tap(find.bySemanticsLabel(RegExp('^Charcoal accent')));
      await tester.pumpAndSettle();
      expect(find.text('Not now'), findsNothing);
      expect(settings.accent, AccentColor.charcoal);

      plus.setDebugUnlock(true);
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Sepia tone'));
      await tester.pumpAndSettle();
      expect(settings.tone, ThemeTone.sepia);
    });

    testWidgets('version history from the editor, gated by Plus', (tester) async {
      await pump(tester);
      await tab(tester, 'Notes');
      final note = store.notesByRecent.first;
      await tester.tap(find.text(note.displayTitle).first);
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Version history'));
      await tester.pumpAndSettle();
      expect(find.text('Not now'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      plus.setDebugUnlock(true);
      await tester.tap(find.bySemanticsLabel('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Version history'));
      await tester.pumpAndSettle();
      expect(find.text('Version History'), findsWidgets);
      expect(find.text('Current'), findsOneWidget, reason: 'the version recorded on open');
      expect(tester.takeException(), isNull);
    });

    testWidgets('save a search as a smart list and open it from Collections', (tester) async {
      await pump(tester);
      plus.setDebugUnlock(true);
      await tester.tap(find.bySemanticsLabel('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(CupertinoSearchTextField), 'tag:work');
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Save as smart list'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(CupertinoTextField).last, 'Work notes');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(store.savedSearches.single.name, 'Work notes');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tab(tester, 'Collections');
      await scrollTo(tester, find.text('Work notes'));
      await tester.tap(find.text('Work notes'));
      await tester.pumpAndSettle();
      expect(find.byType(SearchScreen), findsOneWidget);
      final field = tester.widget<CupertinoSearchTextField>(
        find.descendant(of: find.byType(SearchScreen), matching: find.byType(CupertinoSearchTextField)),
      );
      expect(field.controller!.text, 'tag:work');
    });

    for (final scale in [1.0, 1.8]) {
      testWidgets('paywall, Plus page and app icons lay out at text scale $scale', (tester) async {
        await pump(tester, scale: scale);
        await tab(tester, 'Settings');
        await tester.tap(find.text('Notes Plus'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('See plans'));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -1500), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('free trial'), findsWidgets);
      });
    }
  });
}
