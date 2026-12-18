import 'dart:io';

import 'package:cross_file/cross_file.dart';

import '../editor/block.dart';
import '../models/models.dart' show newId;
import 'native_bridge.dart';

/// Stores images, files and audio added to notes.
///
/// Blocks keep only the file *name*; the folder is resolved at runtime because the
/// app container path on iOS changes between installs and updates.
abstract final class Attachments {
  static Directory? _dir;

  static Future<void> init(String supportDirectory) async {
    _dir = Directory('$supportDirectory/attachments');
    await _dir!.create(recursive: true);
  }

  static bool get isReady => _dir != null;

  static File file(String name) => File('${_dir!.path}/$name');

  static bool exists(String? name) => name != null && isReady && file(name).existsSync();

  /// Copies a picked file into app storage and returns its stored name and size.
  static Future<({String name, int size})> import(XFile source, {String? originalName}) async {
    // Stored under a random id (the display name lives in the block), so file names on disk
    // reveal nothing about the content.
    final base = originalName ?? source.name;
    final dot = base.lastIndexOf('.');
    final ext = dot > 0 ? base.substring(dot).replaceAll(RegExp(r'[^\w.]'), '').toLowerCase() : '';
    final name = '${newId()}$ext';
    final dest = file(name);
    await source.saveTo(dest.path);
    return (name: name, size: await dest.length());
  }

  /// Takes ownership of a file the app may move (e.g. from the Share extension's inbox): it's
  /// renamed into storage, which is instant even for large videos; copied if that isn't possible.
  static Future<({String name, int size})> adopt(String path, {required String originalName}) async {
    final dot = originalName.lastIndexOf('.');
    final ext = dot > 0 ? originalName.substring(dot).replaceAll(RegExp(r'[^\w.]'), '').toLowerCase() : '';
    final name = '${newId()}$ext';
    final dest = file(name);
    final src = File(path);
    try {
      await src.rename(dest.path);
    } on FileSystemException {
      await src.copy(dest.path);
      await src.delete();
    }
    return (name: name, size: await dest.length());
  }

  /// Deletes stored files no note refers to any more (run at startup).
  static Future<void> collectGarbage(Set<String> referenced) async {
    if (_dir == null || !await _dir!.exists()) return;
    await for (final entity in _dir!.list()) {
      final name = entity.uri.pathSegments.last;
      // Thumbnails live next to their file and go with it.
      final owner = name.endsWith('.thumb.png') ? name.substring(0, name.length - '.thumb.png'.length) : name;
      if (entity is File && !referenced.contains(owner)) {
        await entity.delete();
      }
    }
  }

  /// Copies an attachment to a temporary file named after its display name, so files shared
  /// to other apps have a friendly name. Returns the copy's path.
  static Future<String> exportCopy(Block b) async {
    final src = file(b.file!);
    final name = (b.fileName?.trim().isNotEmpty ?? false) ? b.fileName!.trim() : b.file!;
    final dir = Directory('${Directory.systemTemp.path}/share-${DateTime.now().millisecondsSinceEpoch}');
    await dir.create(recursive: true);
    final out = '${dir.path}/${name.replaceAll('/', '-')}';
    await src.copy(out);
    return out;
  }

  /// A cached Quick Look thumbnail for an attachment (PDFs, documents), or null.
  static Future<String?> thumbnailFor(Block b) async {
    if (!exists(b.file)) return null;
    final out = file('${b.file}.thumb.png');
    if (await out.exists()) return out.path;
    return NativeBridge.thumbnail(file(b.file!).path, out.path);
  }

  static Future<void> deleteAll() async {
    if (_dir != null && await _dir!.exists()) {
      await _dir!.delete(recursive: true);
      await _dir!.create(recursive: true);
    }
  }

  static String formatSize(int? bytes) {
    if (bytes == null) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
