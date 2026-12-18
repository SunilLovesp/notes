import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/log.dart';
import '../services/attachments.dart';
import '../services/native_bridge.dart';
import '../state/workspace_store.dart';

// ---------------------------------------------------------------------------
// Transport
// ---------------------------------------------------------------------------

/// One record in the cloud: an entity's JSON (or a file asset), keyed `kind:id`.
class CloudRecord {
  CloudRecord({required this.name, this.json, this.sys, this.tag, required this.modified, this.assetPath});

  final String name;
  final Map<String, Object?>? json;

  /// Opaque server version (CloudKit "system fields"); null for records never saved.
  final String? sys;

  /// Server change tag: identifies the version, so a device can skip versions it already has.
  final String? tag;
  final int modified;
  final String? assetPath;

  String get kind => name.substring(0, name.indexOf(':'));
}

class FetchResult {
  FetchResult(this.records, this.deleted, this.token);
  final List<CloudRecord> records;
  final List<String> deleted;
  final String? token;
}

class SaveResult {
  SaveResult({this.saved = const {}, this.conflicts = const [], this.failed = const {}});

  /// name → (server version, change tag).
  final Map<String, ({String sys, String tag})> saved;

  /// Server copies of records that changed since we last saw them.
  final List<CloudRecord> conflicts;

  /// name → error code.
  final Map<String, String> failed;
}

/// Error codes: retry, tokenExpired, zoneMissing, noAccount, quota, notConfigured, failed.
class CloudException implements Exception {
  CloudException(this.code, {this.retryAfter = 0});
  final String code;
  final double retryAfter;
  bool get retryable => code == 'retry';
  @override
  String toString() => 'CloudException($code)';
}

abstract class CloudTransport {
  /// available, noAccount, restricted, temporarilyUnavailable, notConfigured, unknown
  Future<String> accountStatus();
  Future<FetchResult> fetch(String? token);
  Future<SaveResult> save(List<CloudRecord> records, List<String> deletes);
}

/// CloudKit through the native bridge (see CloudSync in ios/Runner/AppDelegate.swift).
class CloudKitTransport implements CloudTransport {
  static CloudRecord _decode(Map<Object?, Object?> m) {
    final json = m['json'] as String?;
    return CloudRecord(
      name: m['name'] as String,
      json: json == null || json.isEmpty ? null : (jsonDecode(json) as Map).cast<String, Object?>(),
      sys: m['sys'] as String?,
      tag: m['tag'] as String?,
      modified: (m['modified'] as num?)?.toInt() ?? 0,
      assetPath: m['assetPath'] as String?,
    );
  }

  static void _check(Map<Object?, Object?>? r) {
    if (r == null) throw CloudException('notConfigured');
    if (r['error'] != null) {
      throw CloudException(r['error'] as String, retryAfter: (r['retryAfter'] as num?)?.toDouble() ?? 0);
    }
  }

  @override
  Future<String> accountStatus() async => await NativeBridge.cloudStatus() ?? 'notConfigured';

  @override
  Future<FetchResult> fetch(String? token) async {
    final r = await NativeBridge.cloudFetch(token);
    _check(r);
    return FetchResult(
      [for (final m in (r!['records'] as List? ?? const [])) _decode(m as Map<Object?, Object?>)],
      (r['deleted'] as List? ?? const []).cast<String>(),
      r['token'] as String?,
    );
  }

  @override
  Future<SaveResult> save(List<CloudRecord> records, List<String> deletes) async {
    final r = await NativeBridge.cloudSave([
      for (final c in records)
        {
          'name': c.name,
          'type': c.kind,
          'json': c.json == null ? '' : jsonEncode(c.json),
          'sys': c.sys,
          'modified': c.modified.toDouble(),
          'assetPath': c.assetPath,
        },
    ], deletes);
    _check(r);
    return SaveResult(
      saved: {
        for (final e in (r!['saved'] as Map? ?? const {}).entries)
          e.key as String: (sys: (e.value as Map)['sys'] as String, tag: (e.value as Map)['tag'] as String),
      },
      conflicts: [for (final m in (r['conflicts'] as List? ?? const [])) _decode(m as Map<Object?, Object?>)],
      failed: (r['failed'] as Map? ?? const {}).map((k, v) => MapEntry(k as String, '$v')),
    );
  }
}

// ---------------------------------------------------------------------------
// Engine
// ---------------------------------------------------------------------------

enum SyncPhase { off, notConfigured, noAccount, idle, syncing, offline, error }

/// Stable 64-bit FNV-1a fingerprint of an entity's canonical JSON.
String fingerprint(Object? json) {
  var h = 0xcbf29ce484222325;
  for (final b in utf8.encode(_canonical(json))) {
    h ^= b;
    h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
  }
  return h.toRadixString(16);
}

String _canonical(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => '$k').toList()..sort();
    return '{${keys.map((k) => '${jsonEncode(k)}:${_canonical(v[k])}').join(',')}}';
  }
  if (v is List) return '[${v.map(_canonical).join(',')}]';
  return jsonEncode(v);
}

/// Offline-first sync between the local workspace and a [CloudTransport].
///
/// Local edits never wait for the network. A sync pulls remote changes (applying them, or
/// resolving conflicts when the same item changed on both sides) and then pushes local changes.
/// Changes are found by comparing each entity's fingerprint with the one last synced, so no
/// edit path has to remember to mark things dirty.
class SyncEngine extends ChangeNotifier {
  SyncEngine({required this.store, required this.transport});

  final WorkspaceStore store;
  final CloudTransport transport;

  SyncPhase phase = SyncPhase.off;
  String? message;
  DateTime? nextRetry;

  /// Notes created to keep the losing side of a conflict, newest first (this session).
  final conflictCopies = <String>[];

  bool _enabled = false;

  /// Retries are scheduled automatically (off in tests, which retry by hand).
  bool _autoRetry = true;
  bool _running = false;
  bool _again = false;
  int _failures = 0;
  Timer? _retryTimer, _debounce, _periodic;

  bool get enabled => _enabled;
  DateTime? get lastSync => DateTime.tryParse(store.syncState['last'] as String? ?? '');

  Map<String, Map<String, Object?>> _fixRecords() {
    // After loading from JSON the nested maps are Map<String, dynamic>; normalise once.
    final raw = (store.syncState['r'] as Map?) ?? {};
    final fixed = <String, Map<String, Object?>>{
      for (final e in raw.entries) '${e.key}': (e.value as Map).cast<String, Object?>(),
    };
    store.syncState['r'] = fixed;
    return fixed;
  }

  Set<String> get _uploadedAssets {
    final list = (store.syncState['assets'] as List?)?.cast<String>() ?? <String>[];
    return list.toSet();
  }

  /// Number of local changes not yet in the cloud.
  int get pendingChanges {
    final entities = store.syncEntities();
    final records = _safeRecords;
    var n = 0;
    for (final e in entities.entries) {
      if (records[e.key]?['h'] != fingerprint(e.value)) n++;
    }
    n += records.keys.where((k) => !entities.containsKey(k) && !k.startsWith('attachment:')).length;
    return n;
  }

  Map<String, Map<String, Object?>> get _safeRecords {
    final r = store.syncState['r'];
    if (r is Map<String, Map<String, Object?>>) return r;
    return _fixRecords();
  }

  void _set(SyncPhase p, [String? msg]) {
    phase = p;
    message = msg;
    notifyListeners();
  }

  /// Turns sync on or off. With [automatic], syncs after edits, every 5 minutes and on resume.
  void setEnabled(bool on, {bool automatic = true}) {
    _enabled = on;
    _retryTimer?.cancel();
    _periodic?.cancel();
    store.removeListener(_onLocalChange);
    if (!on) {
      _set(SyncPhase.off);
      return;
    }
    _autoRetry = automatic;
    if (!automatic) return;
    store.addListener(_onLocalChange);
    _periodic = Timer.periodic(const Duration(minutes: 5), (_) => syncNow());
    syncNow();
  }

  void _onLocalChange() {
    if (_running) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 4), syncNow);
  }

  /// Called when the app returns to the foreground.
  void onResume() {
    if (_enabled) syncNow();
  }

  Future<void> syncNow() async {
    if (!_enabled) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    _retryTimer?.cancel();
    nextRetry = null;
    try {
      final account = await transport.accountStatus();
      if (account == 'notConfigured') return _set(SyncPhase.notConfigured);
      if (account != 'available') {
        return _set(SyncPhase.noAccount, account == 'noAccount' ? 'Sign in to iCloud in iOS Settings.' : null);
      }
      _set(SyncPhase.syncing);
      await _pull();
      await _push();
      store.syncState['last'] = DateTime.now().toIso8601String();
      store.finishSyncBatch();
      _failures = 0;
      _set(SyncPhase.idle);
    } on CloudException catch (e) {
      _handleError(e);
    } on SocketException catch (e) {
      _handleError(CloudException('retry'), cause: e);
    } catch (e) {
      logError('Sync failed', e);
      _handleError(CloudException('failed'));
    } finally {
      _running = false;
      if (_again) {
        _again = false;
        scheduleMicrotask(syncNow);
      }
    }
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _debounce?.cancel();
    _periodic?.cancel();
    store.removeListener(_onLocalChange);
    super.dispose();
  }

  void _handleError(CloudException e, {Object? cause}) {
    if (cause != null) logError('Sync network error', cause);
    _failures++;
    if (e.code == 'noAccount') return _set(SyncPhase.noAccount, 'Sign in to iCloud in iOS Settings.');
    if (e.code == 'notConfigured') return _set(SyncPhase.notConfigured);
    // Back off: 5s, 10s, 20s … up to 5 minutes (or what the server asks for).
    final seconds = (5 * (1 << (_failures - 1).clamp(0, 6))).clamp(5, 300);
    final wait = Duration(seconds: e.retryAfter > seconds ? e.retryAfter.ceil() : seconds);
    nextRetry = DateTime.now().add(wait);
    if (_autoRetry) _retryTimer = Timer(wait, syncNow);
    if (e.retryable) {
      _set(SyncPhase.offline, 'Waiting for a connection. Your changes are saved on this device.');
    } else if (e.code == 'quota') {
      _set(SyncPhase.error, 'Your iCloud storage is full.');
    } else {
      _set(SyncPhase.error, 'Sync didn\'t finish. It will try again automatically.');
    }
  }

  // ---------- Pull ----------

  Future<void> _pull() async {
    FetchResult result;
    try {
      result = await transport.fetch(store.syncState['token'] as String?);
    } on CloudException catch (e) {
      if (e.code == 'tokenExpired') {
        store.syncState.remove('token');
        result = await transport.fetch(null);
      } else if (e.code == 'zoneMissing') {
        // The cloud copy was reset: forget what we knew and upload everything again.
        store.syncState
          ..remove('token')
          ..remove('assets')
          ..['r'] = <String, Map<String, Object?>>{};
        return;
      } else {
        rethrow;
      }
    }
    final records = _safeRecords;
    final entities = store.syncEntities();
    for (final r in result.records) {
      if (r.kind == 'attachment') {
        await _receiveAsset(r);
        continue;
      }
      _applyRemote(r, entities[r.name], records);
    }
    for (final name in result.deleted) {
      final local = entities[name];
      final known = records[name];
      final dirty = local != null && (known == null || known['h'] != fingerprint(local));
      if (local != null && !dirty) store.applySyncEntity(name, null);
      records.remove(name); // a dirty local copy is uploaded again as a new record
    }
    if (result.token != null) store.syncState['token'] = result.token;
  }

  /// Applies one remote record, resolving a conflict if the local copy also changed.
  void _applyRemote(CloudRecord r, Map<String, Object?>? local, Map<String, Map<String, Object?>> records) {
    final remote = r.json;
    if (remote == null) return;
    final known = records[r.name];
    // A version we already have (including our own upload coming back) isn't a remote change.
    if (known != null && r.tag != null && known['t'] == r.tag) return;
    final remoteHash = fingerprint(remote);
    final localHash = local == null ? null : fingerprint(local);
    final dirty = local == null ? known != null : (known == null || known['h'] != localHash);

    void take() {
      store.applySyncEntity(r.name, remote);
      final applied = store.syncEntities()[r.name];
      records[r.name] = {
        'h': applied == null ? remoteHash : fingerprint(applied),
        's': r.sys,
        't': r.tag,
        'm': r.modified,
      };
    }

    if (!dirty || local == null || localHash == remoteHash) {
      // No local change (or a locally deleted item that was edited elsewhere: the edit wins).
      if (r.kind == 'note' &&
          local != null &&
          store.openNoteIds.contains(r.name.substring(5)) &&
          localHash != remoteHash) {
        _keepCopy(remote);
        records[r.name] = {'h': remoteHash, 's': r.sys, 't': r.tag, 'm': r.modified};
        return;
      }
      return take();
    }

    // Both sides changed.
    if (r.kind == 'note') {
      final id = r.name.substring(5);
      final localTime = DateTime.tryParse(local['updatedAt'] as String? ?? '') ?? DateTime.now();
      final remoteTime =
          DateTime.tryParse(remote['updatedAt'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(r.modified);
      if (remoteTime.isAfter(localTime) && !store.openNoteIds.contains(id)) {
        _keepCopy(local);
        take();
      } else {
        _keepCopy(remote);
        // Keep local, but remember the server's version so our push replaces it cleanly.
        records[r.name] = {'h': remoteHash, 's': r.sys, 't': r.tag, 'm': r.modified};
      }
      return;
    }
    // Other entities: the most recent change wins.
    final localTime = (known?['lm'] as int?) ?? DateTime.now().millisecondsSinceEpoch;
    if (r.modified > localTime) {
      take();
    } else {
      records[r.name] = {'h': remoteHash, 's': r.sys, 't': r.tag, 'm': r.modified};
    }
  }

  void _keepCopy(Map<String, Object?> json) {
    final copy = store.addConflictCopy(json);
    conflictCopies.insert(0, copy.id);
  }

  Future<void> _receiveAsset(CloudRecord r) async {
    final name = r.name.substring('attachment:'.length);
    final path = r.assetPath;
    if (path == null || !Attachments.isReady || Attachments.exists(name)) return;
    try {
      await File(path).copy(Attachments.file(name).path);
      store.syncState['assets'] = {..._uploadedAssets, name}.toList();
    } catch (e) {
      logError('Could not save synced attachment', e);
    }
  }

  // ---------- Push ----------

  Future<void> _push() async {
    for (var round = 0; round < 3; round++) {
      final records = _safeRecords;
      final entities = store.syncEntities();
      final now = DateTime.now().millisecondsSinceEpoch;
      final toSave = <CloudRecord>[];
      for (final e in entities.entries) {
        final known = records[e.key];
        if (known != null && known['h'] == fingerprint(e.value)) continue;
        known?['lm'] ??= now;
        final updated = DateTime.tryParse(e.value['updatedAt'] as String? ?? '');
        toSave.add(
          CloudRecord(
            name: e.key,
            json: e.value,
            sys: known?['s'] as String?,
            modified: updated?.millisecondsSinceEpoch ?? now,
          ),
        );
      }
      final deletes = records.keys.where((k) => !entities.containsKey(k)).toList();
      final uploaded = _uploadedAssets;
      final assets = [
        for (final name in store.referencedAttachments)
          if (!uploaded.contains(name) && Attachments.isReady && Attachments.exists(name))
            CloudRecord(name: 'attachment:$name', modified: now, assetPath: Attachments.file(name).path),
      ];
      if (toSave.isEmpty && deletes.isEmpty && assets.isEmpty) return;

      final all = [...toSave, ...assets];
      final conflicts = <CloudRecord>[];
      final failed = <String, String>{};
      for (var i = 0; i < all.length || (i == 0 && deletes.isNotEmpty); i += 200) {
        final batch = all.sublist(i, (i + 200).clamp(0, all.length));
        final result = await transport.save(batch, i == 0 ? deletes : const []);
        for (final s in result.saved.entries) {
          if (s.key.startsWith('attachment:')) {
            store.syncState['assets'] = {..._uploadedAssets, s.key.substring(11)}.toList();
          } else if (entities.containsKey(s.key)) {
            records[s.key] = {'h': fingerprint(entities[s.key]), 's': s.value.sys, 't': s.value.tag, 'm': now};
          }
        }
        conflicts.addAll(result.conflicts);
        failed.addAll(result.failed);
        if (all.isEmpty) break;
      }
      for (final d in deletes) {
        if (!failed.containsKey(d)) records.remove(d);
      }
      if (failed.values.any((c) => c == 'retry')) throw CloudException('retry');
      if (failed.isNotEmpty) throw CloudException(failed.values.first);
      if (conflicts.isEmpty) return;
      // Someone else changed these meanwhile: merge their version, then push again.
      final fresh = store.syncEntities();
      for (final c in conflicts) {
        _applyRemote(c, fresh[c.name], records);
      }
    }
  }
}
