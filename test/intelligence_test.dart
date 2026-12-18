import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:notes/app.dart';
import 'package:notes/app_providers.dart';
import 'package:notes/editor/block.dart';
import 'package:notes/intelligence/intelligence.dart';
import 'package:notes/models/models.dart';
import 'package:notes/security/authenticator.dart';
import 'package:notes/security/secure_store.dart';
import 'package:notes/state/settings_store.dart';
import 'package:notes/state/workspace_storage.dart';
import 'package:notes/state/workspace_store.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('version one has no intelligence features', () {
    test('no service is available', () {
      const s = IntelligenceServices.none;
      expect(IntelligenceFeature.values.where(s.supports), isEmpty);
      expect(s.any, isFalse);
    });

    test('only the intelligence module and the provider list reference it (no UI is wired up)', () {
      final offenders = [
        for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
          if (f.path.endsWith('.dart') &&
              !f.path.startsWith('lib/intelligence/') &&
              f.path != 'lib/app_providers.dart' &&
              f.readAsStringSync().contains('intelligence/'))
            f.path,
      ];
      expect(offenders, isEmpty);
    });

    test('no user-facing text mentions AI', () {
      final ai = RegExp(r"""['"][^'"\n]*\b(AI|A\.I\.|GPT|LLM|[Aa]rtificial intelligence)\b[^'"\n]*['"]""");
      final hits = [
        for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
          if (f.path.endsWith('.dart') && !f.path.startsWith('lib/intelligence/'))
            for (final (i, line) in f.readAsLinesSync().indexed)
              if (!line.trimLeft().startsWith('//') && ai.hasMatch(line)) '${f.path}:${i + 1}',
      ];
      expect(hits, isEmpty);
    });

    testWidgets('the app provides IntelligenceServices.none', (tester) async {
      SharedPreferences.setMockInitialValues({'onboardingComplete': true});
      final settings = SettingsStore(await SharedPreferences.getInstance());
      final store = WorkspaceStore(MemoryWorkspaceStorage())..seedStarterContent();
      await tester.pumpWidget(
        MultiProvider(
          providers: appProviders(
            settings: settings,
            workspace: store,
            secure: MemorySecureStore(),
            authenticator: FakeAuthenticator(),
          ),
          child: const NotesApp(),
        ),
      );
      await tester.pumpAndSettle();
      final services = tester.element(find.byType(NotesApp)).read<IntelligenceServices>();
      expect(services.any, isFalse);
      expect(find.textContaining(RegExp(r'\bAI\b')), findsNothing);
    });
  });

  group('NoteDocument', () {
    late WorkspaceStore store;
    late Note note;

    setUp(() {
      store = WorkspaceStore(MemoryWorkspaceStorage())..seedStarterContent();
      note = store.notes.firstWhere((n) => n.collectionId != null);
      store.setNoteTags(note, [store.createTag('work').id]);
    });

    test('plain text with context; attachments by name only', () {
      note.blocks.add(Block(type: BlockType.file, file: 'a1b2c3-secret-internal.pdf', fileName: 'Contract.pdf'));
      final d = NoteDocument.of(note, store)!;
      expect(d.title, note.title.trim());
      expect(d.text, contains('Contract.pdf'));
      expect(d.text, isNot(contains('a1b2c3')));
      expect(d.tagNames, ['work']);
      expect(d.collectionPath, isNotNull);
      expect(d.truncated, isFalse);
    });

    test('locked, deleted and empty notes are never processed', () {
      final locked = store.notes[1];
      store.lockNote(locked, Uint8List(32));
      expect(NoteDocument.of(locked, store), isNull);

      final trashed = store.notes[2];
      store.trashNotes([trashed]);
      expect(NoteDocument.of(trashed, store), isNull);

      final empty = store.createNote();
      expect(NoteDocument.of(empty, store), isNull);

      final ids = NoteDocument.all(store).map((d) => d.noteId);
      expect(ids, isNot(contains(locked.id)));
      expect(ids, isNot(contains(trashed.id)));
    });

    test('fingerprint follows content, not metadata; long notes are truncated', () {
      final before = NoteDocument.of(note, store)!.fingerprint;
      store.togglePin(note);
      expect(NoteDocument.of(note, store)!.fingerprint, before);
      note.blocks.add(Block.text(BlockType.paragraph, 'new thought'));
      expect(NoteDocument.of(note, store)!.fingerprint, isNot(before));

      final d = NoteDocument.of(note, store, maxChars: 10)!;
      expect(d.text.length, 10);
      expect(d.truncated, isTrue);
    });

    test('index plan: new and changed notes are upserted; deleted and locked ones removed', () {
      final docs = NoteDocument.all(store);
      expect(planIndexUpdate({}, docs).upsert, hasLength(docs.length));
      final indexed = {for (final d in docs) d.noteId: d.fingerprint};
      expect(planIndexUpdate(indexed, docs).isEmpty, isTrue);

      note.blocks.add(Block.text(BlockType.paragraph, 'edited'));
      final other = store.notes.firstWhere((n) => n != note && !n.locked);
      store.lockNote(other, Uint8List(32));
      final plan = planIndexUpdate(indexed, NoteDocument.all(store));
      expect(plan.upsert.map((d) => d.noteId), [note.id]);
      expect(plan.remove, {other.id});
    });
  });

  group('data written by newer versions is preserved', () {
    test('unknown note, block and workspace fields survive load and save', () {
      final storage = MemoryWorkspaceStorage();
      final store = WorkspaceStore(storage)..seedStarterContent();
      store.flush();
      final j = jsonDecode(storage.data!) as Map<String, Object?>;
      final n = (j['notes'] as List).first as Map<String, Object?>;
      n['summary'] = {'text': 'A short summary', 'for': 'abc'};
      ((n['blocks'] as List).first as Map<String, Object?>)['transcript'] = 'hello';
      j['semanticIndex'] = {'version': 2};
      storage.data = jsonEncode(j);

      final reloaded = WorkspaceStore(storage);
      reloaded.renameNote(reloaded.notes.first, 'Renamed');
      reloaded.flush();
      final out = jsonDecode(storage.data!) as Map<String, Object?>;
      final outNote = (out['notes'] as List).first as Map<String, Object?>;
      expect(outNote['summary'], {'text': 'A short summary', 'for': 'abc'});
      expect(outNote['title'], 'Renamed');
      expect(((outNote['blocks'] as List).first as Map)['transcript'], 'hello');
      expect(out['semanticIndex'], {'version': 2});

      // Undo snapshots and version copies keep block extras too.
      expect(reloaded.notes.first.blocks.first.copy().toJson()['transcript'], 'hello');
    });

    test('known fields win over unknown ones; extras sync; locking drops them', () {
      final note = Note.fromJson({
        'id': 'n',
        'title': 'T',
        'blocks': [],
        'createdAt': '2026-01-01T00:00:00.000',
        'updatedAt': '2026-01-01T00:00:00.000',
        'summary': 'about the note',
      });
      expect(note.toJson()['summary'], 'about the note');
      note.title = 'New';
      expect(note.toJson()['title'], 'New');

      final store = WorkspaceStore(MemoryWorkspaceStorage())..seedStarterContent();
      final target = store.notes.first;
      store.applySyncEntity('note:${target.id}', {...target.toJson(), 'summary': 'from another device'});
      expect(target.toJson()['summary'], 'from another device');

      store.lockNote(target, Uint8List(32));
      expect(target.toJson().containsKey('summary'), isFalse);
      expect(target.extra, isEmpty);
      expect(Note.fromJson({...target.toJson(), 'summary': 'x'}).extra, isEmpty);
    });
  });
}
