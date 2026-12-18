import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';

import '../core/log.dart';
import '../editor/block.dart';
import '../state/workspace_store.dart';
import 'attachments.dart';

/// Backups (full restore) and exports (readable Markdown).
abstract final class Backups {
  static Directory? _dir;

  /// Automatic daily snapshots of the workspace live here (last 7 kept).
  static Future<void> init(String supportDirectory) async {
    _dir = Directory('$supportDirectory/backups');
    await _dir!.create(recursive: true);
  }

  static String _stamp(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Writes today's snapshot if there isn't one yet; keeps the newest [keep].
  static Future<void> autoSnapshot(WorkspaceStore store, {int keep = 7}) async {
    final dir = _dir;
    if (dir == null) return;
    try {
      final today = File('${dir.path}/workspace-${_stamp(DateTime.now())}.json');
      if (!await today.exists()) await today.writeAsString(store.exportJson(), flush: true);
      final all = await snapshots();
      for (final old in all.skip(keep)) {
        await old.file.delete();
      }
    } catch (e) {
      logError('Automatic backup failed', e);
    }
  }

  /// Snapshots, newest first.
  static Future<List<({File file, DateTime date, int size})>> snapshots() async {
    final dir = _dir;
    if (dir == null || !await dir.exists()) return [];
    final out = <({File file, DateTime date, int size})>[];
    await for (final e in dir.list()) {
      if (e is! File || !e.path.endsWith('.json')) continue;
      final m = RegExp(r'workspace-(\d{4}-\d{2}-\d{2})').firstMatch(e.path);
      final date = m == null ? null : DateTime.tryParse(m.group(1)!);
      if (date != null) out.add((file: e, date: date, size: await e.length()));
    }
    out.sort((a, b) => b.date.compareTo(a.date));
    return out;
  }

  static Future<bool> restoreSnapshot(WorkspaceStore store, File snapshot) async {
    final raw = await snapshot.readAsString();
    await autoSnapshotBeforeRestore(store);
    return store.restoreFromJson(raw);
  }

  /// Keeps the current state before a restore, so a restore can itself be undone.
  static Future<void> autoSnapshotBeforeRestore(WorkspaceStore store) async {
    final dir = _dir;
    if (dir == null) return;
    final f = File('${dir.path}/before-restore-${DateTime.now().millisecondsSinceEpoch}.json.bak');
    await f.writeAsString(store.exportJson(), flush: true);
  }

  /// A zip with the workspace and all attachments. Returns the file's path.
  static Future<String> createBackupZip(WorkspaceStore store) async {
    final archive = Archive()..addFile(ArchiveFile.string('workspace.json', store.exportJson()));
    for (final name in store.referencedAttachments) {
      if (Attachments.exists(name)) {
        archive.addFile(ArchiveFile.bytes('attachments/$name', await Attachments.file(name).readAsBytes()));
      }
    }
    final out = File('${Directory.systemTemp.path}/Notes Backup ${_stamp(DateTime.now())}.zip');
    await out.writeAsBytes(ZipEncoder().encodeBytes(archive), flush: true);
    return out.path;
  }

  /// Restores from a backup zip (or a bare workspace .json). Returns an error message or null.
  static Future<String?> restoreBackupFile(WorkspaceStore store, String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      String? json;
      final files = <ArchiveFile>[];
      if (path.toLowerCase().endsWith('.json')) {
        json = utf8.decode(bytes);
      } else {
        final archive = ZipDecoder().decodeBytes(bytes);
        json = archive.find('workspace.json') == null ? null : utf8.decode(archive.find('workspace.json')!.content);
        files.addAll(archive.files.where((f) => f.isFile && f.name.startsWith('attachments/')));
      }
      if (json == null) return 'This file isn\'t a Notes backup.';
      await autoSnapshotBeforeRestore(store);
      for (final f in files) {
        final name = f.name.substring('attachments/'.length);
        if (name.isEmpty || name.contains('/') || !Attachments.isReady || Attachments.exists(name)) continue;
        await Attachments.file(name).writeAsBytes(f.content, flush: true);
      }
      return store.restoreFromJson(json) ? null : 'This backup couldn\'t be read.';
    } catch (e) {
      logError('Restore failed', e);
      return 'This backup couldn\'t be read.';
    }
  }

  /// Exports every note as Markdown, in folders matching your collections, with attachments.
  /// Locked notes are listed but their content isn't exported. Returns the zip's path.
  static Future<String> exportMarkdownZip(WorkspaceStore store) async {
    final archive = Archive();
    final used = <String>{};
    String safe(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-').trim();
    for (final n in store.notesByRecent) {
      final folder = store.pathOf(n.collectionId).map((c) => safe(c.name)).join('/');
      var base = '${folder.isEmpty ? '' : '$folder/'}${safe(n.displayTitle)}';
      var path = '$base.md';
      for (var i = 2; used.contains(path); i++) {
        path = '$base ($i).md';
      }
      used.add(path);
      final tags = store.tagsOf(n).map((t) => '#${t.name}').join(' ');
      final buf = StringBuffer('# ${n.displayTitle}\n\n');
      if (tags.isNotEmpty) buf.writeln('$tags\n');
      if (n.locked) {
        buf.writeln('_This note is locked. Its content isn\'t included in exports._');
      } else {
        buf.writeln(blocksToMarkdown(n.blocks));
        for (final b in n.blocks.where((b) => b.file != null && Attachments.exists(b.file))) {
          final att = 'attachments/${b.file}';
          if (archive.find(att) == null) {
            archive.addFile(ArchiveFile.bytes(att, await Attachments.file(b.file!).readAsBytes()));
          }
          buf.writeln('\n[${b.fileName ?? b.file}](${'../' * (path.split('/').length - 1)}$att)');
        }
      }
      archive.addFile(ArchiveFile.string(path, buf.toString()));
    }
    final out = File('${Directory.systemTemp.path}/Notes Export ${_stamp(DateTime.now())}.zip');
    await out.writeAsBytes(ZipEncoder().encodeBytes(archive), flush: true);
    return out.path;
  }
}
