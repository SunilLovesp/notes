import 'dart:io';

import 'package:flutter/foundation.dart';

/// Where the workspace JSON lives.
abstract class WorkspaceStorage {
  String? read();
  void write(String data);

  /// Moves unreadable data aside so it's never overwritten, then starts fresh.
  void quarantine();
}

/// Stores the workspace in a file. Writes go to a temp file that is then renamed over the
/// original, so a crash mid-write can never leave a half-written workspace behind.
class FileWorkspaceStorage implements WorkspaceStorage {
  FileWorkspaceStorage(String directory, {String name = 'workspace.json'}) : _file = File('$directory/$name');

  final File _file;

  File get _tmp => File('${_file.path}.tmp');

  @override
  String? read() {
    if (_file.existsSync()) return _file.readAsStringSync();
    // A crash between writing the temp file and renaming it leaves only the temp file.
    if (_tmp.existsSync()) return _tmp.readAsStringSync();
    return null;
  }

  @override
  void write(String data) {
    _tmp.writeAsStringSync(data, flush: true);
    _tmp.renameSync(_file.path);
  }

  @override
  void quarantine() {
    if (!_file.existsSync()) return;
    final aside = '${_file.path}.corrupt-${DateTime.now().millisecondsSinceEpoch}';
    _file.renameSync(aside);
    debugPrint('Workspace file was unreadable; kept a copy aside');
  }
}

/// In-memory storage for tests.
class MemoryWorkspaceStorage implements WorkspaceStorage {
  MemoryWorkspaceStorage([this.data]);

  String? data;
  int writes = 0;
  String? quarantined;

  @override
  String? read() => data;

  @override
  void write(String d) {
    data = d;
    writes++;
  }

  @override
  void quarantine() {
    quarantined = data;
    data = null;
  }
}
