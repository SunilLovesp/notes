import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/log.dart';
import '../editor/block.dart';
import '../models/models.dart';
import 'workspace_storage.dart';

/// A saved snapshot of a note's title and content.
class NoteVersion {
  NoteVersion({String? id, required this.noteId, required this.at, required this.title, required this.blocks})
    : id = id ?? newId();

  final String id;
  final String noteId;
  final DateTime at;
  final String title;
  final List<Block> blocks;

  String? _sig;
  String get signature => _sig ??= VersionHistory.signatureOf(title, blocks);

  String get displayTitle => title.trim().isEmpty ? 'Untitled' : title.trim();

  /// First non-empty line of text.
  String get preview {
    for (final b in blocks) {
      final t = b.searchableText.trim();
      if (t.isNotEmpty) return t.split('\n').first;
    }
    return '';
  }

  int get wordCount => blocks.fold(0, (n, b) => n + RegExp(r'\S+').allMatches(b.searchableText).length);

  Map<String, Object?> toJson() => {
    'id': id,
    'note': noteId,
    'at': at.millisecondsSinceEpoch,
    'title': title,
    'blocks': blocks.map((b) => b.toJson()).toList(),
  };

  factory NoteVersion.fromJson(Map<String, Object?> j) => NoteVersion(
    id: j['id'] as String?,
    noteId: j['note'] as String,
    at: DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
    title: j['title'] as String? ?? '',
    blocks: ((j['blocks'] as List?) ?? const []).cast<Map<String, Object?>>().map(Block.fromJson).toList(),
  );
}

/// Version history of notes, kept on this device in its own file (next to the workspace and
/// protected the same way). Versions are recorded when a note is opened and closed, and every
/// [interval] while it's being edited — only when something changed.
///
/// Locked notes are never recorded, and locking a note deletes its history, so no readable copy
/// of a locked note's content is left behind.
class VersionHistory extends ChangeNotifier {
  VersionHistory(this._storage, {DateTime Function()? clock}) : _now = clock ?? DateTime.now {
    _load();
  }

  static const maxPerNote = 50;
  static const keepFor = Duration(days: 90);
  static const interval = Duration(minutes: 10);
  static const keepAtLeast = 3;

  final WorkspaceStorage _storage;
  final DateTime Function() _now;

  /// Oldest first, per note.
  final _versions = <String, List<NoteVersion>>{};

  static String signatureOf(String title, List<Block> blocks) =>
      jsonEncode([title.trim(), for (final b in blocks) (b.toJson()..remove('id'))]);

  void _load() {
    final raw = _storage.read();
    if (raw == null) return;
    try {
      final list = (jsonDecode(raw) as List).cast<Map<String, Object?>>();
      for (final v in list.map(NoteVersion.fromJson)) {
        (_versions[v.noteId] ??= []).add(v);
      }
      for (final l in _versions.values) {
        l.sort((a, b) => a.at.compareTo(b.at));
      }
    } catch (e) {
      logError('Failed to load version history', e);
      _versions.clear();
      _storage.quarantine();
    }
  }

  void _save() {
    try {
      _storage.write(jsonEncode([for (final l in _versions.values) ...l.map((v) => v.toJson())]));
    } catch (e) {
      logError('Failed to save version history', e);
    }
  }

  /// Newest first.
  List<NoteVersion> versionsOf(String noteId) => (_versions[noteId] ?? const []).reversed.toList();

  int get totalCount => _versions.values.fold(0, (n, l) => n + l.length);

  /// Saves [n]'s current content as a version if it differs from the last one. With
  /// [periodic], only does so if the last version is at least [interval] old. Returns whether
  /// a version was recorded.
  bool record(Note n, {bool periodic = false}) {
    if (n.locked || n.isEmpty) return false;
    final list = _versions[n.id];
    final now = _now();
    if (periodic && list != null && list.isNotEmpty && now.difference(list.last.at) < interval) return false;
    final sig = signatureOf(n.title, n.blocks);
    if (list != null && list.isNotEmpty && list.last.signature == sig) return false;
    final v = NoteVersion(noteId: n.id, at: now, title: n.title, blocks: [for (final b in n.blocks) b.copy()]);
    (_versions[n.id] ??= []).add(v);
    _prune(n.id);
    _save();
    notifyListeners();
    return true;
  }

  void _prune(String noteId) {
    final list = _versions[noteId]!;
    final cutoff = _now().subtract(keepFor);
    // Old versions expire, but the few most recent are always kept — including the one from
    // before a note that sat untouched for months was edited again.
    final keep = list.skip(list.length > keepAtLeast ? list.length - keepAtLeast : 0).toSet();
    list.removeWhere((v) => v.at.isBefore(cutoff) && !keep.contains(v));
    if (list.length > maxPerNote) list.removeRange(0, list.length - maxPerNote);
  }

  /// Removes a note's history (when it's locked or permanently deleted).
  void forget(String noteId) {
    if (_versions.remove(noteId) == null) return;
    _save();
    notifyListeners();
  }

  /// Keeps history only for [noteIds] (unlocked notes that still exist).
  void retainOnly(Set<String> noteIds) {
    final before = _versions.length;
    _versions.removeWhere((id, _) => !noteIds.contains(id));
    if (_versions.length != before) {
      _save();
      notifyListeners();
    }
  }

  void clear() {
    _versions.clear();
    _save();
    notifyListeners();
  }
}
