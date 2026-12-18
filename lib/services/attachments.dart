import 'dart:io';

import 'package:cross_file/cross_file.dart';

import '../models/models.dart' show newId;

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
    final base = (originalName ?? source.name).replaceAll(RegExp(r'[^\w.\- ]'), '_');
    final name = '${newId()}_$base';
    final dest = file(name);
    await source.saveTo(dest.path);
    return (name: name, size: await dest.length());
  }

  /// Deletes stored files no note refers to any more (run at startup).
  static Future<void> collectGarbage(Set<String> referenced) async {
    if (_dir == null || !await _dir!.exists()) return;
    await for (final entity in _dir!.list()) {
      if (entity is File && !referenced.contains(entity.uri.pathSegments.last)) {
        await entity.delete();
      }
    }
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
