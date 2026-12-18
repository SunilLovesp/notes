import 'dart:io';

import 'package:flutter/foundation.dart';

/// Where the workspace JSON lives, plus a small edit journal: while a note is being typed,
/// only that note is written (to the journal) every fraction of a second, and the full
/// workspace less often. If the app is killed in between, the journal is replayed at launch.
abstract class WorkspaceStorage {
  String? read();
  void write(String data);

  /// Moves unreadable data aside so it's never overwritten, then starts fresh.
  void quarantine();

  String? readJournal();
  void writeJournal(String data);
  void clearJournal();
}

/// Stores the workspace in a file. Writes go to a temp file that is then renamed over the
/// original, so a crash mid-write can never leave a half-written workspace behind.
class FileWorkspaceStorage implements WorkspaceStorage {
  FileWorkspaceStorage(String directory, {String name = 'workspace.json', this.afterWrite})
    : _file = File('$directory/$name');

  final File _file;

  /// Called with the path of every file written. Renaming a new file into place drops the old
  /// file's data-protection class, so the app uses this to apply it again.
  final void Function(String path)? afterWrite;

  File get _tmp => File('${_file.path}.tmp');
  File get _journal => File('${_file.path}.journal');

  void _atomicWrite(File target, String data) {
    final tmp = File('${target.path}.tmp');
    tmp.writeAsStringSync(data, flush: true);
    tmp.renameSync(target.path);
    afterWrite?.call(target.path);
  }

  @override
  String? read() {
    if (_file.existsSync()) return _file.readAsStringSync();
    // A crash between writing the temp file and renaming it leaves only the temp file.
    if (_tmp.existsSync()) return _tmp.readAsStringSync();
    return null;
  }

  @override
  void write(String data) => _atomicWrite(_file, data);

  @override
  void quarantine() {
    if (!_file.existsSync()) return;
    final aside = '${_file.path}.corrupt-${DateTime.now().millisecondsSinceEpoch}';
    _file.renameSync(aside);
    debugPrint('Workspace file was unreadable; kept a copy aside');
  }

  @override
  String? readJournal() => _journal.existsSync() ? _journal.readAsStringSync() : null;

  @override
  void writeJournal(String data) => _atomicWrite(_journal, data);

  @override
  void clearJournal() {
    if (_journal.existsSync()) _journal.deleteSync();
  }
}

/// In-memory storage for tests.
class MemoryWorkspaceStorage implements WorkspaceStorage {
  MemoryWorkspaceStorage([this.data]);

  String? data;
  String? journal;
  int writes = 0;
  int journalWrites = 0;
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

  @override
  String? readJournal() => journal;

  @override
  void writeJournal(String d) {
    journal = d;
    journalWrites++;
  }

  @override
  void clearJournal() => journal = null;
}
