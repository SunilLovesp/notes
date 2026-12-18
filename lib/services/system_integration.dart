import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';

import '../core/log.dart';
import '../editor/block.dart';
import '../editor/rich_text.dart';
import '../models/models.dart';
import '../state/workspace_store.dart';
import 'attachments.dart';
import 'native_bridge.dart';

/// Home Screen and Lock Screen widgets, the Share extension and Siri/Shortcuts.
///
/// They run outside the app, so they communicate through the shared App Group container
/// (ios/Shared/SharedContainer.swift):
/// - the app publishes `widgets/snapshot.json` — only what widgets and Siri may show;
/// - extensions and intents drop items into `inbox/`, which the app imports. The app is the only
///   writer of the workspace itself.
/// - Links (`com.sunillovesp.notes://note/<id>` …) open specific places in the app.
class SystemIntegration {
  SystemIntegration({
    required this.store,
    required this.containerPath,
    required this.isAppLocked,
    required this.hideContent,
  });

  final WorkspaceStore store;
  final String containerPath;
  final bool Function() isAppLocked;
  final bool Function() hideContent;

  Timer? _debounce;
  String? _lastPublished;
    bool _importing = false;
  bool _importAgain = false;

  /// Starts publishing the widget snapshot whenever the workspace changes.
  void start() {
    store.addListener(schedulePublish);
    publish();
  }

  void dispose() {
    store.removeListener(schedulePublish);
    _debounce?.cancel();
  }

  void schedulePublish() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 1200), publish);
  }

  /// Writes the snapshot if it changed and asks WidgetKit to reload.
  Future<void> publish() async {
    _debounce?.cancel();
    final body = jsonEncode(buildWidgetSnapshot(store, appLocked: isAppLocked(), hideContent: hideContent()));
    if (body == _lastPublished) return;
    try {
      final dir = Directory('$containerPath/widgets');
      await dir.create(recursive: true);
      final tmp = File('${dir.path}/snapshot.json.tmp');
      // `generated` is spliced in so unchanged content compares equal above.
      await tmp.writeAsString(
        '{"generated":${DateTime.now().millisecondsSinceEpoch},${body.substring(1)}',
        flush: true,
      );
      await tmp.rename('${dir.path}/snapshot.json');
      _lastPublished = body;
      await NativeBridge.reloadWidgets();
    } catch (e) {
      logError('Widget snapshot not written', e);
    }
  }

  /// Imports anything the Share extension, widgets or Siri queued. Returns what was added.
    /// A request made while an import is running is handled by running again straight after, so
  /// an item that arrives mid-import isn't left waiting for the next time the app is opened.
  Future<InboxResult> importInbox() async {
    if (_importing) {
      _importAgain = true;
      return const InboxResult();
    }
    _importing = true;
    var notes = 0, tasks = 0, checked = 0;
    try {
      do {
        _importAgain = false;
        final r = await importInboxFrom(store, Directory('$containerPath/inbox'));
        notes += r.notes;
        tasks += r.tasks;
        checked += r.checkedOff;
      } while (_importAgain);
      final result = InboxResult(notes: notes, tasks: tasks, checkedOff: checked);
      if (!result.isEmpty) await publish();
      return result;
    } finally {
      _importing = false;
    }
  }
}

// ---------------------------------------------------------------------------
// Snapshot
// ---------------------------------------------------------------------------

/// What widgets and Siri may show. Locked notes are never included; with App Lock on, or
/// widget content turned off, nothing from notes or tasks is.
Map<String, Object?> buildWidgetSnapshot(
  WorkspaceStore store, {
  required bool appLocked,
  required bool hideContent,
  DateTime? now,
}) {
  final showContent = !appLocked && !hideContent;
  final t = now ?? DateTime.now();
  final today = DateTime(t.year, t.month, t.day);
  final horizon = today.add(const Duration(days: 8));
  String clip(String s, int n) => s.length <= n ? s : '${s.substring(0, n - 1)}…';

  final visible = showContent ? store.notesByRecent.where((n) => !n.locked).toList() : const <Note>[];
  final tasks = showContent
      ? (store.tasks.where((x) {
          if (x.done) return x.completedAt != null && !x.completedAt!.isBefore(today) && x.due != null;
          return x.due != null && x.due!.isBefore(horizon);
        }).toList()..sort((a, b) => a.due!.compareTo(b.due!)))
      : const <TaskItem>[];

  return {
    'appLocked': appLocked,
    'hideContent': hideContent,
    'notes': [
      for (final n in visible.take(8))
        {
          'id': n.id,
          'title': n.displayTitle,
          'preview': clip(n.preview, 120),
          'emoji': n.emoji,
          'updated': n.updatedAt.millisecondsSinceEpoch.toDouble(),
        },
    ],
    'tasks': [
      for (final x in tasks.take(30))
        {
          'id': x.id,
          'title': x.title.trim().isEmpty ? 'Untitled task' : x.title,
          'due': x.due?.millisecondsSinceEpoch.toDouble(),
          'priority': x.priority.index,
          'done': x.done,
        },
    ],
    'titles': [
      for (final n in visible.take(2000)) {'id': n.id, 'title': n.displayTitle},
    ],
  };
}

// ---------------------------------------------------------------------------
// Inbox
// ---------------------------------------------------------------------------

class InboxResult {
  const InboxResult({this.notes = 0, this.tasks = 0, this.checkedOff = 0});
  final int notes;
  final int tasks;
  final int checkedOff;
  bool get isEmpty => notes == 0 && tasks == 0 && checkedOff == 0;

  /// e.g. "Added 1 note and 2 tasks" — null if nothing worth mentioning was added.
  String? get message {
    final parts = [
      if (notes > 0) '$notes ${notes == 1 ? 'note' : 'notes'}',
      if (tasks > 0) '$tasks ${tasks == 1 ? 'task' : 'tasks'}',
    ];
    return parts.isEmpty ? null : 'Added ${parts.join(' and ')}';
  }
}

/// Imports queued items in the order they were created. Items that fail are moved to
/// `inbox/failed` rather than deleted, so nothing shared is silently lost.
Future<InboxResult> importInboxFrom(WorkspaceStore store, Directory inbox) async {
  if (!await inbox.exists()) return const InboxResult();
  final items = await inbox.list().where((e) => e is File && e.path.endsWith('.json')).cast<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  var notes = 0, tasks = 0, checked = 0;
  for (final f in items) {
    try {
      final j = jsonDecode(await f.readAsString()) as Map<String, Object?>;
      switch (j['kind']) {
        case 'note':
          await _importNote(store, inbox, j);
          notes++;
        case 'task':
          final title = (j['title'] as String? ?? '').trim();
          if (title.isEmpty) break;
          final due = j['due'] is num ? DateTime.fromMillisecondsSinceEpoch((j['due'] as num).toInt()) : null;
          store.createTask(title: title, due: due);
          tasks++;
        case 'setTaskDone':
          final t = store.task(j['id'] as String? ?? '');
          if (t != null && t.done != (j['done'] == true)) {
            store.toggleTask(t);
            checked++;
          }
      }
      await f.delete();
    } catch (e) {
      logError('Inbox item not imported', e);
      final failed = Directory('${inbox.path}/failed');
      await failed.create(recursive: true);
      await f.rename('${failed.path}/${f.uri.pathSegments.last}');
    }
  }
  await _removeOrphanFiles(inbox);
  return InboxResult(notes: notes, tasks: tasks, checkedOff: checked);
}

Future<void> _importNote(WorkspaceStore store, Directory inbox, Map<String, Object?> j) async {
  final text = (j['text'] as String? ?? '').trim();
  final url = (j['url'] as String? ?? '').trim();
  var title = (j['title'] as String? ?? '').trim();
  final blocks = <Block>[if (text.isNotEmpty) ...parseMarkdown(text)];
  if (url.isNotEmpty) {
    blocks.add(Block(type: BlockType.link, url: url, text: RichContent.plain(title.isEmpty ? url : title)));
  }
  for (final f in ((j['files'] as List?) ?? const []).cast<Map<String, Object?>>()) {
    final path = '${inbox.path}/${f['path']}';
    if (!File(path).existsSync() || !Attachments.isReady) continue;
    final name = (f['name'] as String?) ?? 'Attachment';
    final stored = await Attachments.adopt(path, originalName: name);
    final type = switch (f['kind']) {
      'image' => BlockType.image,
      'audio' => BlockType.audio,
      _ => BlockType.file,
    };
    blocks.add(Block(type: type, file: stored.name, fileName: name, fileSize: stored.size));
  }
  if (title.isEmpty && text.isEmpty && url.isNotEmpty) title = Uri.tryParse(url)?.host ?? '';
  store.createNote(title: title, blocks: blocks.isEmpty ? null : blocks);
}

/// Files left by an extension that was closed before it finished.
Future<void> _removeOrphanFiles(Directory inbox) async {
  final files = Directory('${inbox.path}/files');
  if (!await files.exists()) return;
  final pending = await inbox.list().where((e) => e is File && e.path.endsWith('.json')).toList();
  if (pending.isNotEmpty) return;
  final cutoff = DateTime.now().subtract(const Duration(hours: 1));
  await for (final e in files.list()) {
    if (e is File && (await e.lastModified()).isBefore(cutoff)) await e.delete();
  }
}

// ---------------------------------------------------------------------------
// Links
// ---------------------------------------------------------------------------

enum AppLinkKind { newNote, newTask, note, task, search, tasks, notes }

/// A link into the app from a widget, Siri or Shortcuts.
class AppLink {
  const AppLink(this.kind, [this.argument]);
  final AppLinkKind kind;
  final String? argument;

  static const scheme = 'com.sunillovesp.notes';

  static AppLink? parse(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != scheme) return null;
    final segments = [uri.host, ...uri.pathSegments].where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return null;
    final id = segments.length > 1 ? segments[1] : null;
    return switch (segments.first) {
      'new-note' => const AppLink(AppLinkKind.newNote),
      'new-task' => const AppLink(AppLinkKind.newTask),
      'note' when id != null => AppLink(AppLinkKind.note, id),
      'task' when id != null => AppLink(AppLinkKind.task, id),
      'search' => AppLink(AppLinkKind.search, uri.queryParameters['q'] ?? ''),
      'tasks' => const AppLink(AppLinkKind.tasks),
      'notes' => const AppLink(AppLinkKind.notes),
      _ => null,
    };
  }

  @override
  bool operator ==(Object other) => other is AppLink && other.kind == kind && other.argument == argument;

  @override
  int get hashCode => Object.hash(kind, argument);
}

/// Pops back to the tab shell so a link always lands somewhere predictable.
void popToShell(BuildContext context) => Navigator.of(context).popUntil((r) => r.isFirst);
