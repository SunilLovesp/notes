import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:notes/editor/block.dart';
import 'package:notes/models/models.dart';
import 'package:notes/security/note_crypto.dart';
import 'package:notes/state/workspace_storage.dart';
import 'package:notes/state/workspace_store.dart';
import 'package:notes/sync/sync_engine.dart';

/// An in-memory CloudKit stand-in: versioned records, a change log for tokens, and
/// "save only if unchanged" conflict detection.
class FakeCloud implements CloudTransport {
  final records = <String, ({Map<String, Object?> json, int version, int modified})>{};
  final _log = <(int, String)>[];
  int _seq = 0;
  bool offline = false;
  String status = 'available';
  int saves = 0;

  void _guard() {
    if (offline) throw CloudException('retry');
  }

  @override
  Future<String> accountStatus() async => status;

  @override
  Future<FetchResult> fetch(String? token) async {
    _guard();
    final since = token == null ? 0 : int.parse(token);
    final changed = <String>{
      for (final (s, n) in _log)
        if (s > since) n,
    };
    return FetchResult(
      [
        for (final n in changed)
          if (records[n] != null)
            CloudRecord(
              name: n,
              json: records[n]!.json,
              sys: 'v${records[n]!.version}',
              tag: 'v${records[n]!.version}',
              modified: records[n]!.modified,
            ),
      ],
      [
        for (final n in changed)
          if (records[n] == null) n,
      ],
      '$_seq',
    );
  }

  @override
  Future<SaveResult> save(List<CloudRecord> recs, List<String> deletes) async {
    _guard();
    saves++;
    final saved = <String, ({String sys, String tag})>{};
    final conflicts = <CloudRecord>[];
    for (final r in recs) {
      final cur = records[r.name];
      if (cur != null && r.sys != 'v${cur.version}') {
        conflicts.add(
          CloudRecord(
            name: r.name,
            json: cur.json,
            sys: 'v${cur.version}',
            tag: 'v${cur.version}',
            modified: cur.modified,
          ),
        );
        continue;
      }
      final v = (cur?.version ?? 0) + 1;
      records[r.name] = (
        json: jsonDecode(jsonEncode(r.json ?? {})) as Map<String, Object?>,
        version: v,
        modified: r.modified,
      );
      _log.add((++_seq, r.name));
      saved[r.name] = (sys: 'v$v', tag: 'v$v');
    }
    for (final d in deletes) {
      records.remove(d);
      _log.add((++_seq, d));
    }
    return SaveResult(saved: saved, conflicts: conflicts);
  }
}

class Device {
  Device(FakeCloud cloud) : store = WorkspaceStore(MemoryWorkspaceStorage()) {
    engine = SyncEngine(store: store, transport: cloud)..setEnabled(true, automatic: false);
  }
  final WorkspaceStore store;
  late final SyncEngine engine;
  Future<void> sync() => engine.syncNow();
  Note noteTitled(String t) => store.notes.firstWhere((n) => n.title == t);
}

void main() {
  late FakeCloud cloud;
  late Device a, b;

  setUp(() {
    cloud = FakeCloud();
    a = Device(cloud);
    b = Device(cloud);
  });

  test('notes, folders, tags and tasks reach the other device', () async {
    final folder = a.store.createCollection(name: 'Work');
    final note = a.store.createNote(title: 'Plan', body: 'Ship it', collectionId: folder.id);
    a.store.setNoteTags(note, [a.store.createTag('urgent').id]);
    a.store.createTask(title: 'Review', collectionId: folder.id);
    await a.sync();
    expect(a.engine.phase, SyncPhase.idle);
    expect(a.engine.pendingChanges, 0);
    await b.sync();
    final got = b.noteTitled('Plan');
    expect(got.body, 'Ship it');
    expect(b.store.collection(got.collectionId)?.name, 'Work');
    expect(b.store.tagsOf(got).map((t) => t.name), ['urgent']);
    expect(b.store.tasks.single.title, 'Review');
  });

  test('a remote edit updates the same object in place', () async {
    final note = a.store.createNote(title: 'Plan', body: 'v1');
    await a.sync();
    await b.sync();
    b.store.updateNote(b.noteTitled('Plan'), blocks: parseMarkdown('v2'));
    await b.sync();
    await a.sync();
    expect(identical(a.store.note(note.id), note), isTrue);
    expect(note.body, 'v2');
  });

  test('edits on both devices: newer wins, the other is kept as a conflicted copy', () async {
    a.store.createNote(title: 'Plan', body: 'base');
    await a.sync();
    await b.sync();
    final na = a.noteTitled('Plan'), nb = b.noteTitled('Plan');
    a.store.updateNote(na, blocks: parseMarkdown('from A'));
    na.updatedAt = DateTime.now().subtract(const Duration(minutes: 5));
    b.store.updateNote(nb, blocks: parseMarkdown('from B'));
    await a.sync(); // A uploads first
    await b.sync(); // B sees A's change while holding its own newer edit
    await a.sync();
    for (final d in [a, b]) {
      expect(d.noteTitled('Plan').body, 'from B');
      expect(d.noteTitled('Plan (conflicted copy)').body, 'from A');
    }
    expect(b.engine.conflictCopies, hasLength(1));
  });

  test('a note being edited is never overwritten in place', () async {
    final note = a.store.createNote(title: 'Plan', body: 'mine');
    await a.sync();
    await b.sync();
    b.store.updateNote(b.noteTitled('Plan'), blocks: parseMarkdown('theirs'));
    await b.sync();
    a.store.openNoteIds.add(note.id);
    await a.sync();
    expect(note.body, 'mine');
    expect(a.noteTitled('Plan (conflicted copy)').body, 'theirs');
  });

  test('an edit beats a delete from another device', () async {
    final note = a.store.createNote(title: 'Plan', body: 'v1');
    await a.sync();
    await b.sync();
    a.store.deleteNotesPermanently([note]);
    b.store.updateNote(b.noteTitled('Plan'), blocks: parseMarkdown('kept'));
    await a.sync();
    await b.sync();
    await a.sync();
    expect(a.noteTitled('Plan').body, 'kept');
    expect(b.noteTitled('Plan').body, 'kept');
  });

  test('an untouched note deleted elsewhere is deleted here', () async {
    final note = a.store.createNote(title: 'Old');
    await a.sync();
    await b.sync();
    a.store.deleteNotesPermanently([note]);
    await a.sync();
    await b.sync();
    expect(b.store.notes.where((n) => n.title == 'Old'), isEmpty);
  });

  test('offline: edits stay local, sync waits, then recovers', () async {
    cloud.offline = true;
    a.store.createNote(title: 'Draft', body: 'written offline');
    await a.sync();
    expect(a.engine.phase, SyncPhase.offline);
    expect(a.engine.nextRetry, isNotNull);
    expect(a.engine.pendingChanges, greaterThan(0));
    expect(a.noteTitled('Draft').body, 'written offline');
    cloud.offline = false;
    await a.sync();
    expect(a.engine.phase, SyncPhase.idle);
    await b.sync();
    expect(b.noteTitled('Draft').body, 'written offline');
  });

  test('locked notes travel only as ciphertext', () async {
    final key = NoteCrypto.newKey();
    final note = a.store.createNote(title: 'Secret', body: 'the plaintext');
    a.store.lockNote(note, key);
    await a.sync();
    final cloudJson = jsonEncode(cloud.records.values.map((r) => r.json).toList());
    expect(cloudJson, isNot(contains('the plaintext')));
    await b.sync();
    final onB = b.noteTitled('Secret');
    expect(onB.sealed, isTrue);
    expect(b.store.unsealNote(onB, key), isTrue);
    expect(onB.body, isEmpty, reason: 'locked notes never expose a body');
    expect(onB.blocks.single.text.text, 'the plaintext');
  });

  test('status when iCloud isn\'t available', () async {
    cloud.status = 'notConfigured';
    await a.sync();
    expect(a.engine.phase, SyncPhase.notConfigured);
    cloud.status = 'noAccount';
    await a.sync();
    expect(a.engine.phase, SyncPhase.noAccount);
  });

  test('nothing to do means no uploads', () async {
    a.store.createNote(title: 'x');
    await a.sync();
    final before = cloud.saves;
    await a.sync();
    expect(cloud.saves, before);
  });
}
