import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notes/editor/block.dart';
import 'package:notes/editor/rich_text.dart';
import 'package:notes/features/search/search_engine.dart';
import 'package:notes/models/models.dart';
import 'package:notes/services/attachments.dart';
import 'package:notes/services/backup.dart';
import 'package:notes/state/workspace_storage.dart';
import 'package:notes/state/workspace_store.dart';

/// Checks that scale up: thousands of notes, large attachments, and recovering from a crash in
/// the middle of typing. Time limits are generous (tests run unoptimised); they catch regressions
/// of an order of magnitude, not small slowdowns.
void main() {
  WorkspaceStore bigStore(MemoryWorkspaceStorage storage, {int count = 5000}) {
    final r = Random(1);
    const words = ['meeting', 'project', 'garden', 'travel', 'budget', 'recipe', 'idea', 'plan', 'review'];
    String para(int n) => List.generate(n, (_) => words[r.nextInt(words.length)]).join(' ');
    final store = WorkspaceStore(storage);
    final now = DateTime.now();
    for (var i = 0; i < count; i++) {
      store.notes.add(
        Note(
          id: 'n$i',
          title: 'Note $i ${para(3)}',
          blocks: [for (var b = 0; b < 10; b++) Block.text(BlockType.paragraph, para(30))],
          createdAt: now,
          updatedAt: now.subtract(Duration(minutes: i)),
        ),
      );
    }
    return store;
  }

  group('thousands of notes', () {
    test('search stays fast', () {
      final store = bigStore(MemoryWorkspaceStorage());
      final engine = SearchEngine(store);
      engine.run(SearchQuery.parse('warm up the cache'));
      for (final q in ['garden', 'garden budget', 'nothing-matches-this']) {
        final sw = Stopwatch()..start();
        final r = engine.run(SearchQuery.parse(q));
        expect(sw.elapsedMilliseconds, lessThan(250), reason: q);
        if (q == 'garden') {
          expect(r.notes, hasLength(greaterThan(4000)));
          expect(r.notes.first.snippet, contains('garden'));
        }
      }
    });

    testWidgets('typing writes only the journal; the full workspace waits for a pause', (tester) async {
      final storage = MemoryWorkspaceStorage();
      final store = bigStore(storage, count: 2000)..flush();
      final writes = storage.writes;
      final note = store.notes.first;
      // 3 seconds of typing, a keystroke every 100 ms.
      for (var i = 0; i < 30; i++) {
        note.blocks.first.text = RichContent.plain('typing $i');
        store.noteContentChanged(note);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(storage.writes, writes, reason: 'no full save while typing steadily');
      expect(storage.journalWrites, greaterThan(0));
      expect(storage.journal!.length, lessThan(20000), reason: 'the journal holds only the edited note');
      await tester.pump(const Duration(seconds: 2));
      expect(storage.writes, writes + 1, reason: 'saved once typing pauses');
      expect(storage.data, contains('typing 29'));
      expect(storage.journal, isNull);

      // Typing without a pause still saves fully at least every 15 seconds.
      for (var i = 0; i < 170; i++) {
        note.blocks.first.text = RichContent.plain('long burst $i');
        store.noteContentChanged(note);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(storage.writes, writes + 2);
      await tester.pump(const Duration(seconds: 3));
    });

    test('the workspace parses on a background isolate, identically', () async {
      final storage = MemoryWorkspaceStorage();
      bigStore(storage, count: 300).flush();
      final dir = await Directory.systemTemp.createTemp('parse');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/workspace.json';
      File(path).writeAsStringSync(storage.data!);
      final parsed = await WorkspaceStore.parseInBackground(path);
      expect(parsed, isNotNull);
      final a = WorkspaceStore(storage, preloaded: parsed);
      final b = WorkspaceStore(storage);
      expect(a.notes.length, 300);
      expect(a.notes.map((n) => n.body), b.notes.map((n) => n.body));
      expect(await WorkspaceStore.parseInBackground('${dir.path}/missing.json'), isNull);
      File(path).writeAsStringSync('{broken');
      expect(await WorkspaceStore.parseInBackground(path), isNull);
    });
  });

  group('recovering interrupted editing', () {
    test('edits in the journal are replayed after a crash', () async {
      final storage = MemoryWorkspaceStorage();
      final store = WorkspaceStore(storage)..seedStarterContent();
      store.flush();
      final note = store.notes.first;
      note.blocks.add(Block.text(BlockType.paragraph, 'typed just before the crash'));
      store.noteContentChanged(note);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(storage.journal, contains('typed just before the crash'));
      expect(storage.data, isNot(contains('typed just before the crash')), reason: 'full save not yet due');

      // The app is killed here; next launch:
      final relaunched = WorkspaceStore(storage);
      expect(relaunched.note(note.id)!.body, contains('typed just before the crash'));
      expect(storage.data, contains('typed just before the crash'), reason: 'recovered edits are saved properly');
      expect(storage.journal, isNull);
    });

    test('a stale journal never overwrites newer content', () {
      final storage = MemoryWorkspaceStorage();
      final store = WorkspaceStore(storage)..seedStarterContent();
      final note = store.notes.first;
      final stale = note.toJson()..['updatedAt'] = DateTime(2000).toIso8601String();
      (stale['blocks'] as List).add(Block.text(BlockType.paragraph, 'old draft').toJson());
      store.flush();
      storage.journal = jsonEncode({
        'notes': [stale],
      });
      final relaunched = WorkspaceStore(storage);
      expect(relaunched.note(note.id)!.body, isNot(contains('old draft')));
      expect(storage.journal, isNull);
    });

    test('an unreadable journal is discarded without touching the workspace', () {
      final storage = MemoryWorkspaceStorage();
      WorkspaceStore(storage)
        ..seedStarterContent()
        ..flush();
      final before = storage.data;
      storage.journal = '{oops';
      final relaunched = WorkspaceStore(storage);
      expect(relaunched.notes, isNotEmpty);
      expect(storage.data, before);
      expect(storage.journal, isNull);
    });

    test('locked notes are journaled encrypted', () async {
      final storage = MemoryWorkspaceStorage();
      final store = WorkspaceStore(storage)..seedStarterContent();
      final note = store.notes.first;
      store.lockNote(note, Uint8List(32), keepOpen: true);
      note.blocks.add(Block.text(BlockType.paragraph, 'secret plans'));
      store.noteContentChanged(note);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(storage.journal, isNotNull);
      expect(storage.journal, isNot(contains('secret plans')));
      store.flush();
    });
  });

  group('large attachments', () {
    test('backups stream attachments and restore them byte for byte', () async {
      final root = await Directory.systemTemp.createTemp('big');
      addTearDown(() => root.delete(recursive: true));
      await Attachments.init(root.path);
      await Backups.init(root.path);
      final bytes = Uint8List(24 * 1024 * 1024);
      for (var i = 0; i < bytes.length; i += 4096) {
        bytes[i] = i % 251;
      }
      Attachments.file('video.mov').writeAsBytesSync(bytes);
      final store = WorkspaceStore(MemoryWorkspaceStorage())..seedStarterContent();
      store.notes.first.blocks.add(Block(type: BlockType.file, file: 'video.mov', fileName: 'Clip.mov'));

      final zip = await Backups.createBackupZip(store);
      final archive = ZipDecoder().decodeStream(InputFileStream(zip));
      expect(archive.find('attachments/video.mov')!.size, bytes.length);
      expect(archive.find('attachments/video.mov')!.compression, CompressionType.none);

      Attachments.file('video.mov').deleteSync();
      expect(await Backups.restoreBackupFile(store, zip), isNull);
      expect(Attachments.file('video.mov').readAsBytesSync(), bytes);
    });
  });
}
