import '../core/log.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../editor/block.dart';
import '../models/models.dart';
import '../security/note_crypto.dart';
import '../services/reminders.dart';
import 'templates.dart';
import 'version_history.dart';
import 'workspace_storage.dart';

/// Holds all notes, tasks, collections and activity for the current workspace.
/// Data is stored locally as JSON; frequent edits (typing) are batched so the editor stays smooth,
/// and [flush] writes immediately (called when leaving the editor and when the app is backgrounded).
class WorkspaceStore extends ChangeNotifier {
  /// [preloaded] is the workspace already parsed off the main thread (see [parseInBackground]);
  /// without it the file is read and parsed here.
  WorkspaceStore(this._storage, {VersionHistory? history, ParsedWorkspace? preloaded})
    : history = history ?? VersionHistory(MemoryWorkspaceStorage()) {
    preloaded != null ? _adopt(preloaded) : _load();
    _replayJournal();
    _retainHistory();
  }

  /// Reads and parses the workspace file on a background isolate, so a large workspace doesn't
  /// hold up the first frame. Returns null if there's no file or it can't be parsed (the
  /// constructor then handles it, including setting an unreadable file aside).
  static Future<ParsedWorkspace?> parseInBackground(String path) => Isolate.run(() {
    try {
      final f = File(path);
      final raw = f.existsSync() ? f.readAsStringSync() : null;
      return raw == null ? null : ParsedWorkspace.parse(raw);
    } catch (_) {
      return null;
    }
  });

  void _retainHistory() => history.retainOnly({
    for (final n in notes)
      if (!n.locked) n.id,
  });

  /// Version history of notes (device-local).
  final VersionHistory history;

  static const _maxActivity = 40;
  static const _batchDelay = Duration(milliseconds: 300);

  final WorkspaceStorage _storage;
  Timer? _saveTimer;
  bool _dirty = false;

  final List<Note> notes = [];
  final List<TaskItem> tasks = [];
  final List<Collection> collections = [];
  final List<Activity> activity = [];

  final List<TaskCategory> categories = [];
  bool _defaultCategoriesCreated = false;

  /// Delivers task reminders as notifications (a no-op until the app installs a real one).
  ReminderScheduler reminders = NoopReminderScheduler();

  /// How the top level of Collections is sorted.
  FolderSort rootSort = FolderSort.manual;

  /// Set once the default collections were offered, so deleted ones aren't recreated.
  bool _defaultsCreated = false;
  final List<Tag> tags = [];
  final List<NoteTemplate> customTemplates = [];

  /// Saved searches ("smart lists").
  final List<SavedSearch> savedSearches = [];

  /// Built-in templates followed by the user's own.
  List<NoteTemplate> get templates => [...builtInTemplates, ...customTemplates];

  // ---------- Persistence ----------

  void _load() {
    final raw = _storage.read();
    if (raw == null) return;
    try {
      _adopt(ParsedWorkspace.parse(raw));
    } catch (e) {
      // Never overwrite data we couldn't read: set the file aside and start clean.
      logError('Failed to load workspace', e);
      notes.clear();
      tasks.clear();
      collections.clear();
      activity.clear();
      _storage.quarantine();
    }
  }

  void _adopt(ParsedWorkspace p) {
    notes.addAll(p.notes);
    tasks.addAll(p.tasks);
    collections.addAll(p.collections);
    activity.addAll(p.activity);
    categories.addAll(p.categories);
    tags.addAll(p.tags);
    syncState = p.syncState;
    customTemplates.addAll(p.templates);
    savedSearches.addAll(p.searches);
    _defaultCategoriesCreated = p.defaultCategories;
    _unknownSections
      ..clear()
      ..addAll(p.unknown);
    rootSort = p.rootSort;
    _defaultsCreated = p.defaultCollections;
    _purgeExpiredTrash();
    if (p.needsResave) _dirty = true;
  }

  /// Applies edits that were journaled but not yet in the workspace file (the app was killed
  /// while a note was being edited), then saves them properly.
  void _replayJournal() {
    final raw = _storage.readJournal();
    if (raw == null) return;
    var recovered = 0;
    try {
      final list = ((jsonDecode(raw) as Map)['notes'] as List).cast<Map<String, Object?>>();
      for (final j in list) {
        final incoming = Note.fromJson(j);
        final i = notes.indexWhere((n) => n.id == incoming.id);
        if (i < 0) {
          notes.add(incoming);
        } else if (!incoming.updatedAt.isBefore(notes[i].updatedAt)) {
          notes[i] = incoming;
        } else {
          continue;
        }
        recovered++;
      }
    } catch (e) {
      logError('Discarded unreadable edit journal', e);
    }
    if (recovered > 0) {
      _dirty = true;
      _save();
    } else {
      _storage.clearJournal();
    }
  }

  /// Records a change. Immediate changes notify and save now.
  void _changed({bool immediate = true}) {
    _dirty = true;
    _saveTimer?.cancel();
    if (immediate) {
      notifyListeners();
      _save();
    } else {
      _saveTimer = Timer(_batchDelay, () {
        notifyListeners();
        _save();
      });
    }
  }

  static const _fullSaveIdle = Duration(seconds: 2);
  static const _fullSaveMax = Duration(seconds: 15);
    Timer? _fullSaveTimer;
    Timer? _journalTimer;
  Timer? _maxSaveTimer;
  final _journaled = <String>{};

  /// Typing in a note: within a fraction of a second only that note is written (to the
  /// journal); the whole workspace is written after a short pause, or at least every
  /// [_fullSaveMax] while typing continues, and always on [flush].
  void _edited(Note n) {
        _dirty = true;
    _journaled.add(n.id);
    // Journal at least every [_batchDelay] while typing (throttled, not debounced, so a crash in
    // the middle of a long burst loses at most a fraction of a second)…
    _journalTimer ??= Timer(_batchDelay, () {
      _journalTimer = null;
      _writeJournal();
    });
    // …while other screens refresh once typing pauses.
    _saveTimer?.cancel();
    _saveTimer = Timer(_batchDelay, notifyListeners);
        void fullSave() {
      if (_saveTimer?.isActive ?? false) {
        _saveTimer!.cancel();
        notifyListeners();
      }
      _save();
    }

    _fullSaveTimer?.cancel();
    _fullSaveTimer = Timer(_fullSaveIdle, fullSave);
    _maxSaveTimer ??= Timer(_fullSaveMax, fullSave);
  }

  void _writeJournal() {
    if (_journaled.isEmpty) return;
    try {
      _refreshCiphers(); // locked notes are journaled encrypted, like everywhere else
      _storage.writeJournal(
        jsonEncode({
          'notes': [for (final id in _journaled) ?note(id)?.toJson()],
        }),
      );
    } catch (e) {
      logError('Failed to write edit journal', e);
    }
  }

    void _save() {
    _fullSaveTimer?.cancel();
        _journalTimer?.cancel();
    _journalTimer = null;
    _maxSaveTimer?.cancel();
    _maxSaveTimer = null;
    if (!_dirty) return;
    _dirty = false;
    try {
      _storage.write(_encode());
            _journaled.clear();
      _storage.clearJournal();
    } catch (e) {
      _dirty = true;
      logError('Failed to save workspace', e);
    }
  }

  String _encode() {
    _refreshCiphers();
    return jsonEncode(_toJson());
  }

  /// Top-level sections written by a newer version of the app (e.g. a future AI index or
  /// chat history), kept so saving from this version doesn't erase them.
  final _unknownSections = <String, Object?>{};
  static const _knownSections = {
    'notes', 'tasks', 'collections', 'activity', 'categories', 'tags', 'templates', 'searches', //
    'defaultCategories', 'rootSort', 'defaultCollections', 'sync',
  };

  Map<String, Object?> _toJson() => ({
    ..._unknownSections,
    'notes': notes.map((e) => e.toJson()).toList(),
    'tasks': tasks.map((e) => e.toJson()).toList(),
    'collections': collections.map((e) => e.toJson()).toList(),
    'activity': activity.map((e) => e.toJson()).toList(),
    'categories': categories.map((e) => e.toJson()).toList(),
    'tags': tags.map((e) => e.toJson()).toList(),
    'templates': customTemplates.map((e) => e.toJson()).toList(),
    'searches': savedSearches.map((e) => e.toJson()).toList(),
    'defaultCategories': _defaultCategoriesCreated,
    'rootSort': rootSort.name,
    'defaultCollections': _defaultsCreated,
    'sync': syncState,
  });

  /// Writes everything now. Always writes (not only when marked dirty) so nothing can be
  /// missed when the app is about to be suspended or a screen closes.
  void flush() {
    if (_saveTimer?.isActive ?? false) {
      _saveTimer!.cancel();
      notifyListeners();
    }
    _dirty = true;
    _save();
  }

  /// Every attachment file name referenced by any note (including deleted ones still restorable
  /// and locked ones whose content is encrypted).
  Set<String> get referencedAttachments => {
    for (final n in notes) ...[
      for (final b in n.blocks)
        if (b.file != null) b.file!,
      ...n.lockedFiles,
    ],
  };

  // ---------- Locked notes ----------

  /// The note-encryption key while locked notes are open this session (never saved here).
  Uint8List? noteKey;
  final _unsealed = <String>{};

  bool isUnsealed(Note n) => _unsealed.contains(n.id);

  /// Re-encrypts open locked notes so their current content is what gets saved or synced.
  void _refreshCiphers() {
    final key = noteKey;
    if (key == null) return;
    for (final id in _unsealed) {
      final n = note(id);
      if (n == null || !n.locked) continue;
      n.cipher = NoteCrypto.encrypt(jsonEncode(n.blocks.map((b) => b.toJson()).toList()), key);
      n.lockedFiles
        ..clear()
        ..addAll(n.blocks.where((b) => b.file != null).map((b) => b.file!));
    }
  }

  /// Encrypts a note's content and locks it. With [keepOpen] (locking from the editor) the
  /// content stays decrypted in memory until the editor closes; otherwise it's sealed now.
  void lockNote(Note n, Uint8List key, {bool keepOpen = false}) {
    noteKey = key;
    n.locked = true;
    // Plain-text versions — or data derived from the content — would defeat the lock.
    history.forget(n.id);
    n.extra.clear();
    _unsealed.add(n.id);
    _refreshCiphers();
    if (keepOpen) {
      n.contentChanged();
      _changed(immediate: true);
    } else {
      sealNote(n);
    }
  }

  /// Decrypts a locked note into memory. Returns false if [key] can't open it.
  bool unsealNote(Note n, Uint8List key) {
    if (!n.locked || n.cipher == null) return true;
    if (isUnsealed(n)) return true;
    try {
      final list = (jsonDecode(NoteCrypto.decrypt(n.cipher!, key)) as List).cast<Map<String, Object?>>();
      noteKey = key;
      n.replaceContent(list.map(Block.fromJson).toList());
      _unsealed.add(n.id);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Re-encrypts an open locked note and clears its content from memory.
  void sealNote(Note n) {
    if (!_unsealed.contains(n.id)) return;
    _refreshCiphers();
    _unsealed.remove(n.id);
    n.replaceContent([]);
    if (_unsealed.isEmpty) noteKey = null;
    _changed(immediate: true);
  }

  /// Seals every open locked note (when the app goes to the background).
  void sealAll() {
    for (final id in _unsealed.toList()) {
      final n = note(id);
      if (n != null) sealNote(n);
    }
    _unsealed.clear();
    noteKey = null;
  }

  /// Removes the lock from an open locked note; its content is saved normally again.
  void removeLock(Note n) {
    if (!n.locked || !isUnsealed(n)) return;
    n.locked = false;
    n.cipher = null;
    n.lockedFiles.clear();
    _unsealed.remove(n.id);
    if (_unsealed.isEmpty) noteKey = null;
    n.contentChanged();
    _changed(immediate: true);
  }

  /// Verifies that [key] opens the locked notes in this workspace (used for recovery keys).
  bool keyOpensLockedNotes(Uint8List key) {
    final sample = notes.where((n) => n.locked && n.cipher != null).firstOrNull;
    if (sample == null) return true;
    try {
      NoteCrypto.decrypt(sample.cipher!, key);
      return true;
    } catch (_) {
      return false;
    }
  }

  List<Note> get lockedNotes => notes.where((n) => n.locked).toList();

  /// The workspace as JSON (what a backup contains). Locked notes stay encrypted.
  String exportJson() {
    _refreshCiphers();
    return jsonEncode(_toJson());
  }

  /// Replaces the whole workspace with a backup. Returns false — changing nothing — if the
  /// backup can't be read. After restoring, sync treats everything as new and reconciles it
  /// with iCloud (conflicting notes are kept as copies).
  bool restoreFromJson(String raw) {
    final probe = MemoryWorkspaceStorage(raw);
    final other = WorkspaceStore(probe);
    if (probe.quarantined != null) return false;
    sealAll();
    notes
      ..clear()
      ..addAll(other.notes);
    tasks
      ..clear()
      ..addAll(other.tasks);
    collections
      ..clear()
      ..addAll(other.collections);
    activity
      ..clear()
      ..addAll(other.activity);
    categories
      ..clear()
      ..addAll(other.categories);
    tags
      ..clear()
      ..addAll(other.tags);
    customTemplates
      ..clear()
      ..addAll(other.customTemplates);
    savedSearches
      ..clear()
      ..addAll(other.savedSearches);
    _unknownSections
      ..clear()
      ..addAll(other._unknownSections);
    rootSort = other.rootSort;
    _defaultsCreated = other._defaultsCreated;
    _defaultCategoriesCreated = other._defaultCategoriesCreated;
    syncState = {};
    ensureDefaultCollections();
    _retainHistory();
    _changed(immediate: true);
    resyncReminders();
    return true;
  }

  /// Raw sync bookkeeping, owned by the sync engine and saved with the workspace.
  Map<String, Object?> syncState = {};

  // ---------- Sync support ----------

  /// Notes open in the editor; sync never overwrites these in place.
  final openNoteIds = <String>{};

  /// Every syncable entity as JSON, keyed `kind:id`. Device-only fields are left out.
  Map<String, Map<String, Object?>> syncEntities() {
    _refreshCiphers();
    return {
      for (final n in notes) 'note:${n.id}': n.toJson()..remove('scroll'),
      for (final t in tasks) 'task:${t.id}': t.toJson(),
      for (final c in collections) 'folder:${c.id}': c.toJson(),
      for (final t in tags) 'tag:${t.id}': t.toJson(),
      for (final c in categories) 'category:${c.id}': c.toJson(),
      for (final t in customTemplates) 'template:${t.id}': t.toJson(),
      for (final s in savedSearches) 'search:${s.id}': s.toJson(),
    };
  }

  /// Applies an entity from the cloud (null deletes it). Existing objects are updated in place,
  /// so screens holding them keep working. Call [finishSyncBatch] afterwards.
  void applySyncEntity(String key, Map<String, Object?>? json) {
    final colon = key.indexOf(':');
    final kind = key.substring(0, colon);
    final id = key.substring(colon + 1);
    void upsert<T>(
      List<T> list,
      String Function(T) idOf,
      T Function(Map<String, Object?>) parse,
      void Function(T, T) copy,
    ) {
      final i = list.indexWhere((e) => idOf(e) == id);
      if (json == null) {
        if (i >= 0) list.removeAt(i);
        return;
      }
      final incoming = parse(json);
      if (i >= 0) {
        copy(list[i], incoming);
      } else {
        list.add(incoming);
      }
    }

    switch (kind) {
      case 'note':
        upsert<Note>(notes, (n) => n.id, Note.fromJson, (a, b) {
          a
            ..title = b.title
            ..emoji = b.emoji
            ..collectionId = b.collectionId
            ..pinned = b.pinned
            ..favorite = b.favorite
            ..archived = b.archived
            ..deletedAt = b.deletedAt
            ..updatedAt = b.updatedAt
            ..order = b.order
            ..reminder = b.reminder
            ..reminderRepeat = b.reminderRepeat
            ..locked = b.locked
            ..cipher = b.cipher;
          a.setTagIdsFrom(b.tagIds);
          a.lockedFiles
            ..clear()
            ..addAll(b.lockedFiles);
          _unsealed.remove(a.id);
          if (b.locked) history.forget(a.id);
          a.extra
            ..clear()
            ..addAll(b.extra);
          a.replaceContent(b.blocks);
        });
      case 'task':
        upsert<TaskItem>(tasks, (t) => t.id, TaskItem.fromJson, (a, b) => a.assignFrom(b..done = b.done));
      case 'folder':
        upsert<Collection>(collections, (c) => c.id, Collection.fromJson, (a, b) {
          a
            ..name = b.name
            ..emoji = b.emoji
            ..colorIndex = b.colorIndex
            ..parentId = b.parentId
            ..favorite = b.favorite
            ..order = b.order
            ..sort = b.sort;
        });
      case 'tag':
        upsert<Tag>(tags, (t) => t.id, Tag.fromJson, (a, b) {
          a
            ..name = b.name
            ..colorIndex = b.colorIndex;
        });
      case 'category':
        upsert<TaskCategory>(categories, (c) => c.id, TaskCategory.fromJson, (a, b) {
          a
            ..name = b.name
            ..emoji = b.emoji
            ..colorIndex = b.colorIndex;
        });
      case 'template':
        upsert<NoteTemplate>(customTemplates, (t) => t.id, NoteTemplate.fromJson, (a, b) {
          a
            ..name = b.name
            ..emoji = b.emoji
            ..description = b.description
            ..title = b.title;
          a.blocks
            ..clear()
            ..addAll(b.blocks);
        });
      case 'search':
        upsert<SavedSearch>(savedSearches, (s) => s.id, SavedSearch.fromJson, (a, b) => a.assignFrom(b));
    }
  }

  /// Keeps a version that lost a conflict as a separate note, so nothing is lost.
  Note addConflictCopy(Map<String, Object?> json) {
    final src = Note.fromJson(json);
    final now = DateTime.now();
    final copy = Note(
      id: newId(),
      title: '${src.displayTitle} (conflicted copy)',
      blocks: [for (final b in src.blocks) b.copy(newIdentity: true)],
      emoji: src.emoji,
      collectionId: src.collectionId,
      tagIds: List.of(src.tagIds),
      locked: src.locked,
      cipher: src.cipher,
      lockedFiles: List.of(src.lockedFiles),
      createdAt: now,
      updatedAt: now,
    );
    notes.add(copy);
    return copy;
  }

  void finishSyncBatch() {
    _retainHistory();
    _changed(immediate: true);
    resyncReminders();
  }

  void reset() {
    _saveTimer?.cancel();
    _fullSaveTimer?.cancel();
    _journaled.clear();
    notes.clear();
    tasks.clear();
    collections.clear();
    activity.clear();
    rootSort = FolderSort.manual;
    _defaultsCreated = false;
    categories.clear();
    _defaultCategoriesCreated = false;
    syncState = {};
    sealAll();
    tags.clear();
    customTemplates.clear();
    savedSearches.clear();
    _unknownSections.clear();
    history.clear();
    _dirty = true;
    _save();
    notifyListeners();
  }

  void _log(ActivityKind kind, String refId, String label) {
    // Collapse repeated edits of the same item into one entry.
    if (kind == ActivityKind.noteEdited &&
        activity.isNotEmpty &&
        activity.first.refId == refId &&
        activity.first.kind != ActivityKind.taskCompleted) {
      activity[0] = Activity(kind: activity.first.kind, refId: refId, label: label, at: DateTime.now());
      return;
    }
    activity.insert(0, Activity(kind: kind, refId: refId, label: label, at: DateTime.now()));
    if (activity.length > _maxActivity) activity.removeRange(_maxActivity, activity.length);
  }

  // ---------- Queries ----------

  /// Active notes (not archived or deleted), most recently edited first.
  List<Note> get notesByRecent =>
      notes.where((n) => n.isActive).toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  List<Note> get pinnedNotes => notesByRecent.where((n) => n.pinned).toList();
  List<Note> get favoriteNotes => notesByRecent.where((n) => n.favorite).toList();
  List<Note> get archivedNotes =>
      notes.where((n) => n.archived && !n.isTrashed).toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  List<Note> get trashedNotes =>
      notes.where((n) => n.isTrashed).toList()..sort((a, b) => b.deletedAt!.compareTo(a.deletedAt!));

  /// Activity entries, hiding ones that point at archived or deleted notes.
  List<Activity> get visibleActivity => activity.where((a) => note(a.refId)?.isActive ?? true).toList();

  /// Any note by id, including archived and deleted ones.
  Note? note(String id) => notes.where((n) => n.id == id).firstOrNull;
  TaskItem? task(String id) => tasks.where((t) => t.id == id).firstOrNull;
  Collection? collection(String? id) => id == null ? null : collections.where((c) => c.id == id).firstOrNull;

  /// Top-level collections in the user's chosen order (the Archive always last).
  List<Collection> get rootCollections => childrenOf(null);

  /// Sub-folders of [parentId] (null = top level), sorted by the parent's folder sort.
  List<Collection> childrenOf(String? parentId) {
    final sort = parentId == null ? rootSort : (collection(parentId)?.sort ?? FolderSort.manual);
    final list = collections.where((c) => c.parentId == parentId).toList();
    int cmp(Collection a, Collection b) {
      if (a.isArchive != b.isArchive) return a.isArchive ? 1 : -1;
      return switch (sort) {
        FolderSort.manual => a.order != b.order ? a.order.compareTo(b.order) : a.createdAt.compareTo(b.createdAt),
        FolderSort.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        FolderSort.edited => lastActivity(b).compareTo(lastActivity(a)),
        FolderSort.created => b.createdAt.compareTo(a.createdAt),
      };
    }

    return list..sort(cmp);
  }

  Collection? get archiveCollection => collections.where((c) => c.isArchive).firstOrNull;

  /// Every folder nested anywhere below [id].
  List<Collection> descendantsOf(String id) {
    final out = <Collection>[];
    void walk(String p) {
      for (final c in collections.where((c) => c.parentId == p)) {
        out.add(c);
        walk(c.id);
      }
    }

    walk(id);
    return out;
  }

  /// Folders from the top level down to [id] (inclusive).
  List<Collection> pathOf(String? id) {
    final out = <Collection>[];
    var c = collection(id);
    final seen = <String>{};
    while (c != null && seen.add(c.id)) {
      out.insert(0, c);
      c = collection(c.parentId);
    }
    return out;
  }

  /// "Work / Meetings" — used where folders are listed flat.
  String pathLabel(String? id) => pathOf(id).map((c) => c.name).join(' / ');

  int depthOf(String id) => pathOf(id).length - 1;

  /// The most recent change to anything inside a folder (for "Last edited" sorting).
  DateTime lastActivity(Collection c) {
    final ids = {c.id, ...descendantsOf(c.id).map((d) => d.id)};
    var latest = c.createdAt;
    for (final n in notes) {
      if (ids.contains(n.collectionId) && n.isActive && n.updatedAt.isAfter(latest)) latest = n.updatedAt;
    }
    return latest;
  }

  /// Notes directly inside a folder, in the folder's sort order. The Archive shows archived notes.
  List<Note> notesIn(String collectionId) {
    final c = collection(collectionId);
    if (c != null && c.isArchive) return archivedNotes;
    final list = notes.where((n) => n.isActive && n.collectionId == collectionId).toList();
    switch (c?.sort ?? FolderSort.manual) {
      case FolderSort.manual:
        list.sort((a, b) => a.order != b.order ? a.order.compareTo(b.order) : b.updatedAt.compareTo(a.updatedAt));
      case FolderSort.name:
        list.sort((a, b) => a.displayTitle.toLowerCase().compareTo(b.displayTitle.toLowerCase()));
      case FolderSort.edited:
        list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      case FolderSort.created:
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    return list;
  }

  List<TaskItem> tasksIn(String collectionId) => tasks.where((t) => t.collectionId == collectionId).toList();
  int itemCount(String collectionId) => notesIn(collectionId).length + tasksIn(collectionId).length;

  /// Notes, tasks and folders anywhere inside [collectionId] matching [query].
  ({List<Note> notes, List<TaskItem> tasks, List<Collection> collections}) searchIn(String collectionId, String query) {
    final q = query.trim().toLowerCase();
    final folder = collection(collectionId);
    final sub = descendantsOf(collectionId);
    final ids = {collectionId, ...sub.map((c) => c.id)};
    final scopeNotes = folder != null && folder.isArchive
        ? archivedNotes
        : notesByRecent.where((n) => ids.contains(n.collectionId)).toList();
    return (
      notes: scopeNotes.where((n) => n.title.toLowerCase().contains(q) || n.body.toLowerCase().contains(q)).toList(),
      tasks: tasks
          .where(
            (t) =>
                ids.contains(t.collectionId) &&
                (t.title.toLowerCase().contains(q) || t.notes.toLowerCase().contains(q)),
          )
          .toList(),
      collections: sub.where((c) => c.name.toLowerCase().contains(q)).toList(),
    );
  }

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Open tasks due today or earlier, followed by tasks completed today.
  List<TaskItem> get todayTasks {
    final today = _day(DateTime.now());
    final open = tasks.where((t) => !t.done && t.due != null && !_day(t.due!).isAfter(today)).toList()
      ..sort((a, b) => a.due!.compareTo(b.due!));
    final doneToday = tasks.where((t) => t.done && t.completedAt != null && _day(t.completedAt!) == today).toList();
    return [...open, ...doneToday];
  }

  List<TaskItem> get upcomingReminders {
    final now = DateTime.now();
    return tasks.where((t) => !t.done && t.reminder != null && t.reminder!.isAfter(now)).toList()
      ..sort((a, b) => a.reminder!.compareTo(b.reminder!));
  }

  // ---------- Notes ----------

  Note createNote({String title = '', String body = '', List<Block>? blocks, String? emoji, String? collectionId}) {
    final now = DateTime.now();
    final intoArchive = collection(collectionId)?.isArchive ?? false;
    final n = Note(
      id: newId(),
      title: title,
      body: body,
      blocks: blocks,
      emoji: emoji,
      collectionId: intoArchive ? null : collectionId,
      archived: intoArchive,
      createdAt: now,
      updatedAt: now,
      order: intoArchive ? 0 : _topNoteOrder(collectionId),
    );
    notes.add(n);
    _log(ActivityKind.noteCreated, n.id, n.displayTitle);
    _changed(immediate: true);
    return n;
  }

  /// Creates a note from a template: blocks are copied, `{{date}}` in the title becomes today's
  /// date and empty date blocks get today's date.
  Note createFromTemplate(NoteTemplate t, {String? collectionId}) {
    final now = DateTime.now();
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final date = '${days[now.weekday - 1]}, ${months[now.month - 1]} ${now.day}';
    final n = createNote(
      title: (t.title.isEmpty ? t.name : t.title).replaceAll('{{date}}', date),
      emoji: t.emoji,
      collectionId: collectionId,
    );
    n.replaceContent([
      for (final b in t.blocks) b.copy(newIdentity: true)..date = b.type == BlockType.date ? (b.date ?? now) : b.date,
    ]);
    _changed(immediate: true);
    return n;
  }

  /// Saves a note's content as a reusable template.
  NoteTemplate saveAsTemplate(Note n, {required String name, required String emoji, String description = ''}) {
    final t = NoteTemplate(
      name: name.trim(),
      emoji: emoji,
      description: description.trim(),
      title: n.title,
      blocks: [for (final b in n.blocks) b.copy(newIdentity: true)],
    );
    customTemplates.add(t);
    _changed(immediate: true);
    return t;
  }

  void updateTemplate(NoteTemplate t, {String? name, String? emoji, String? description}) {
    if (t.builtIn) return;
    if (name != null && name.trim().isNotEmpty) t.name = name.trim();
    if (emoji != null) t.emoji = emoji;
    if (description != null) t.description = description.trim();
    _changed(immediate: true);
  }

  /// Deletes a custom template; returns an undo function.
  VoidCallback deleteTemplate(NoteTemplate t) {
    final i = customTemplates.indexOf(t);
    if (i < 0) return () {};
    customTemplates.removeAt(i);
    _changed(immediate: true);
    return () {
      customTemplates.insert(i.clamp(0, customTemplates.length), t);
      _changed(immediate: true);
    };
  }

  /// Call after the editor mutates `n.blocks`. Saves are batched while typing.
  void noteContentChanged(Note n) {
    n.contentChanged();
    n.updatedAt = DateTime.now();
    _log(ActivityKind.noteEdited, n.id, n.displayTitle);
    _edited(n);
  }

  /// Remembers reading position without counting as an edit.
  void setScrollOffset(Note n, double offset) {
    if ((n.scrollOffset - offset).abs() < 1) return;
    n.scrollOffset = offset;
    _dirty = true;
  }

  void updateNote(Note n, {String? title, List<Block>? blocks, String? emoji, bool clearEmoji = false}) {
    if (title != null) n.title = title;
    if (blocks != null) n.replaceContent(blocks);
    if (emoji != null) n.emoji = emoji;
    if (clearEmoji) n.emoji = null;
    n.updatedAt = DateTime.now();
    _log(ActivityKind.noteEdited, n.id, n.displayTitle);
    _edited(n);
  }

  void renameNote(Note n, String title) {
    final t = title.trim();
    if (t == n.title) return;
    updateNote(n, title: t);
    _changed(immediate: true);
  }

  void togglePin(Note n) => setPinned([n], !n.pinned);
  void toggleFavorite(Note n) => setFavorite([n], !n.favorite);
  void moveNote(Note n, String? collectionId) => moveNotes([n], collectionId);

  void setPinned(Iterable<Note> ns, bool pinned) {
    for (final n in ns) {
      n.pinned = pinned;
    }
    _changed(immediate: true);
  }

  void setFavorite(Iterable<Note> ns, bool favorite) {
    for (final n in ns) {
      n.favorite = favorite;
    }
    _changed(immediate: true);
  }

  /// Moves notes into a folder (null = no collection). Moving into the Archive archives them;
  /// moving an archived note anywhere else unarchives it. Moved notes go to the top of the folder.
  void moveNotes(Iterable<Note> ns, String? collectionId) {
    final target = collection(collectionId);
    if (target != null && target.isArchive) {
      for (final n in ns) {
        n.archived = true;
      }
    } else {
      var top = _topNoteOrder(collectionId);
      for (final n in ns.toList().reversed) {
        if (n.collectionId != collectionId || n.archived) n.order = --top;
        n.collectionId = collectionId;
        n.archived = false;
      }
    }
    _changed(immediate: true);
  }

  double _topNoteOrder(String? collectionId) {
    final inFolder = notes.where((n) => n.collectionId == collectionId && n.isActive);
    return inFolder.isEmpty ? 0 : inFolder.map((n) => n.order).reduce((a, b) => a < b ? a : b) - 1;
  }

  /// Drag-and-drop reordering: puts [n] just before or after [target] in the same folder,
  /// switching the folder to manual sorting so the new position sticks.
  void reorderNote(Note n, Note target, {required bool before}) {
    final folderId = target.collectionId;
    final folder = collection(folderId);
    if (folder != null && folder.sort != FolderSort.manual) _freezeNoteOrder(folder);
    final siblings = notesIn(folderId ?? '').where((x) => x.id != n.id).toList();
    final i = siblings.indexOf(target);
    if (i < 0) return;
    final prev = before ? (i > 0 ? siblings[i - 1] : null) : target;
    final next = before ? target : (i + 1 < siblings.length ? siblings[i + 1] : null);
    n.collectionId = folderId;
    n.archived = false;
    n.order = _between(prev?.order, next?.order);
    _changed(immediate: true);
  }

  /// Turns the current displayed order into manual positions.
  void _freezeNoteOrder(Collection folder) {
    for (final (i, x) in notesIn(folder.id).indexed) {
      x.order = i.toDouble();
    }
    folder.sort = FolderSort.manual;
  }

  static double _between(double? a, double? b) {
    if (a == null && b == null) return 0;
    if (a == null) return b! - 1;
    if (b == null) return a + 1;
    return (a + b) / 2;
  }

  /// Copies notes next to the originals. Copies start unpinned so they don't crowd the top.
  List<Note> duplicateNotes(Iterable<Note> ns) {
    final now = DateTime.now();
    final copies = [
      for (final n in ns)
        Note(
          id: newId(),
          title: n.title.trim().isEmpty ? '' : '${n.title.trim()} copy',
          blocks: [for (final b in n.blocks) b.copy(newIdentity: true)],
          emoji: n.emoji,
          collectionId: n.collectionId,
          favorite: n.favorite,
          tagIds: List.of(n.tagIds),
          locked: n.locked && !isUnsealed(n),
          cipher: n.locked && !isUnsealed(n) ? n.cipher : null,
          lockedFiles: n.locked ? List.of(n.lockedFiles) : null,
          createdAt: now,
          updatedAt: now,
        ),
    ];
    notes.addAll(copies);
    for (final c in copies) {
      _log(ActivityKind.noteCreated, c.id, c.displayTitle);
    }
    _changed(immediate: true);
    return copies;
  }

  // ---------- Smart lists ----------

  SavedSearch addSavedSearch(SavedSearch s) {
    s.name = s.name.trim().isEmpty ? 'Smart list' : s.name.trim();
    savedSearches.add(s);
    _changed(immediate: true);
    return s;
  }

  void renameSavedSearch(SavedSearch s, String name) {
    if (name.trim().isEmpty) return;
    s.name = name.trim();
    _changed(immediate: true);
  }

  /// Deletes a smart list (only the saved search — never any notes). Returns an undo.
  VoidCallback deleteSavedSearch(SavedSearch s) {
    final i = savedSearches.indexOf(s);
    if (i < 0) return () {};
    savedSearches.removeAt(i);
    _changed(immediate: true);
    return () {
      savedSearches.insert(i.clamp(0, savedSearches.length), s);
      _changed(immediate: true);
    };
  }

  /// Creates a new note from a saved version of [source], next to it.
  Note restoreVersionAsCopy(Note source, NoteVersion v) {
    final now = DateTime.now();
    final copy = Note(
      id: newId(),
      title: '${v.displayTitle} (restored)',
      blocks: [for (final b in v.blocks) b.copy(newIdentity: true)],
      emoji: source.emoji,
      collectionId: source.collectionId,
      tagIds: List.of(source.tagIds),
      createdAt: now,
      updatedAt: now,
    );
    notes.add(copy);
    _log(ActivityKind.noteCreated, copy.id, copy.displayTitle);
    _changed(immediate: true);
    return copy;
  }

  void setArchived(Iterable<Note> ns, bool archived) {
    for (final n in ns) {
      n.archived = archived;
      _syncNote(n);
    }
    _changed(immediate: true);
  }

  /// Moves notes to Recently Deleted, where they can be restored for [trashRetention].
  void trashNotes(Iterable<Note> ns) {
    final now = DateTime.now();
    for (final n in ns) {
      n.deletedAt = now;
      _syncNote(n);
    }
    _changed(immediate: true);
  }

  void restoreNotes(Iterable<Note> ns) {
    for (final n in ns) {
      n.deletedAt = null;
      _syncNote(n);
    }
    _changed(immediate: true);
  }

  void deleteNotesPermanently(Iterable<Note> ns) {
    final ids = ns.map((n) => n.id).toSet();
    for (final id in ids) {
      reminders.sync('note:$id', null);
    }
    notes.removeWhere((n) => ids.contains(n.id));
    ids.forEach(history.forget);
    for (final t in tasks) {
      t.noteIds.removeWhere(ids.contains);
    }
    activity.removeWhere((a) => ids.contains(a.refId));
    _changed(immediate: true);
  }

  void emptyTrash() => deleteNotesPermanently(trashedNotes);

  static const trashRetention = Duration(days: 30);

  /// Days left before a deleted note is purged.
  int daysLeftInTrash(Note n) =>
      n.deletedAt == null ? 0 : (trashRetention - DateTime.now().difference(n.deletedAt!)).inDays.clamp(0, 30);

  void _purgeExpiredTrash() {
    final cutoff = DateTime.now().subtract(trashRetention);
    final expired = notes.where((n) => n.deletedAt != null && n.deletedAt!.isBefore(cutoff)).map((n) => n.id).toSet();
    if (expired.isEmpty) return;
    notes.removeWhere((n) => expired.contains(n.id));
    activity.removeWhere((a) => expired.contains(a.refId));
  }

  /// Notes opened via quick-create and left empty are discarded rather than cluttering any list.
  void discardIfEmpty(Note n) {
    if (n.isEmpty && notes.contains(n)) deleteNotesPermanently([n]);
  }

  // ---------- Tasks ----------

  TaskItem createTask({
    required String title,
    String notes = '',
    DateTime? due,
    DateTime? reminder,
    TaskPriority priority = TaskPriority.none,
    String? collectionId,
    String? categoryId,
    List<Subtask>? subtasks,
    List<String>? noteIds,
    RepeatRule repeat = RepeatRule.none,
  }) {
    final t = TaskItem(
      id: newId(),
      title: title,
      notes: notes,
      due: due,
      reminder: reminder,
      priority: priority,
      collectionId: (collection(collectionId)?.isArchive ?? false) ? null : collectionId,
      categoryId: categoryId,
      subtasks: subtasks,
      noteIds: noteIds,
      repeat: repeat,
      createdAt: DateTime.now(),
    );
    tasks.add(t);
    _log(ActivityKind.taskCreated, t.id, t.title);
    _changed(immediate: true);
    _syncTask(t);
    return t;
  }

  /// Call after editing a task's fields.
  void updateTask(TaskItem t) {
    _changed(immediate: true);
    _syncTask(t);
  }

  /// Completes or reopens a task. Completing a repeating task instead moves it to its next
  /// occurrence (the completion is still logged) and returns the new due/reminder date.
  DateTime? toggleTask(TaskItem t) {
    if (!t.done && t.repeat != RepeatRule.none && (t.due != null || t.reminder != null)) {
      _log(ActivityKind.taskCompleted, t.id, t.title);
      final base = t.due ?? t.reminder!;
      var next = t.repeat.next(base);
      // Skip occurrences already in the past so the task lands in the future.
      final today = _day(DateTime.now());
      while (_day(next).isBefore(today)) {
        next = t.repeat.next(next);
      }
      final shift = next.difference(base);
      if (t.due != null) t.due = _day(t.due!.add(shift));
      if (t.reminder != null) t.reminder = t.reminder!.add(shift);
      for (final st in t.subtasks) {
        st.done = false;
      }
      _changed(immediate: true);
      _syncTask(t);
      return t.due ?? t.reminder;
    }
    t.done = !t.done;
    t.completedAt = t.done ? DateTime.now() : null;
    if (t.done) _log(ActivityKind.taskCompleted, t.id, t.title);
    _changed(immediate: true);
    _syncTask(t);
    return null;
  }

  // ---------- Reminders ----------

  static String _priorityLine(TaskItem t) =>
      t.priority.index >= TaskPriority.high.index ? ' · ${t.priority.label} priority' : '';

  Reminder? _taskReminder(TaskItem t) {
    if (t.done || t.reminder == null) return null;
    final due = t.due == null
        ? 'Task'
        : _day(t.due!) == _day(DateTime.now())
        ? 'Due today'
        : 'Due ${t.due!.month}/${t.due!.day}';
    return Reminder(
      key: 'task:${t.id}',
      title: t.title,
      body: '$due${_priorityLine(t)}',
      when: t.reminder!,
      isTask: true,
    );
  }

  /// When a note's reminder fires next (accounting for repeats), or null.
  DateTime? nextNoteReminder(Note n) => _noteReminder(n)?.nextFire;

  Reminder? _noteReminder(Note n) {
    if (!n.isActive || n.reminder == null) return null;
    return Reminder(
      key: 'note:${n.id}',
      title: '${n.emoji ?? '📝'} ${n.displayTitle}',
      body: n.preview.isEmpty ? 'Note reminder' : n.preview,
      when: n.reminder!,
      repeat: n.reminderRepeat,
      isTask: false,
    );
  }

  void _syncTask(TaskItem t) => reminders.sync('task:${t.id}', _taskReminder(t));
  void _syncNote(Note n) => reminders.sync('note:${n.id}', _noteReminder(n));

  /// Every reminder that should currently be scheduled.
  List<Reminder> get allReminders => [
    ...tasks.map(_taskReminder).whereType<Reminder>(),
    ...notes.map(_noteReminder).whereType<Reminder>(),
  ];

  /// Re-schedules everything (at launch and after notification settings change).
  Future<void> resyncReminders() => reminders.syncAll(allReminders);

  /// Sets or clears a note's reminder.
  void setNoteReminder(Note n, DateTime? when, {RepeatRule repeat = RepeatRule.none}) {
    n.reminder = when;
    n.reminderRepeat = when == null ? RepeatRule.none : repeat;
    _changed(immediate: true);
    _syncNote(n);
  }

  /// Notes with a reminder still to come, soonest first.
  List<Note> get notesWithReminders {
    final list = notes.where((n) => _noteReminder(n)?.nextFire != null).toList();
    list.sort((a, b) => _noteReminder(a)!.nextFire!.compareTo(_noteReminder(b)!.nextFire!));
    return list;
  }

  /// "Mark as Done" chosen on a notification.
  void completeFromNotification(String key) {
    if (!key.startsWith('task:')) return;
    final t = task(key.substring(5));
    if (t != null && !t.done) toggleTask(t);
  }

  // ---------- Tags ----------

  Tag? tag(String? id) => id == null ? null : tags.where((t) => t.id == id).firstOrNull;
  Tag? tagNamed(String name) {
    final n = name.trim().toLowerCase();
    return tags.where((t) => t.name.toLowerCase() == n).firstOrNull;
  }

  /// Tags on a note (skipping any that were deleted).
  List<Tag> tagsOf(Note n) => n.tagIds.map(tag).whereType<Tag>().toList();

  int tagUsage(Tag t) => notes.where((n) => !n.isTrashed && n.tagIds.contains(t.id)).length;

  /// Returns the existing tag with this name (ignoring case) or creates one.
  Tag createTag(String name, {int? colorIndex}) {
    final clean = name.trim().replaceAll(RegExp(r'^#+'), '');
    final existing = tagNamed(clean);
    if (existing != null) return existing;
    final t = Tag(name: clean, colorIndex: colorIndex ?? (tags.length * 3 + 4) % 9);
    tags.add(t);
    _changed(immediate: true);
    return t;
  }

  void setNoteTags(Note n, List<String> tagIds) {
    n.tagIds
      ..clear()
      ..addAll(tagIds.toSet());
    _changed(immediate: true);
  }

  void toggleNoteTag(Note n, Tag t) {
    n.tagIds.contains(t.id) ? n.tagIds.remove(t.id) : n.tagIds.add(t.id);
    _changed(immediate: true);
  }

  /// Renames a tag. If another tag already has that name, returns it (the caller can offer to
  /// merge) and leaves both unchanged.
  Tag? renameTag(Tag t, String name) {
    final clean = name.trim().replaceAll(RegExp(r'^#+'), '');
    if (clean.isEmpty) return null;
    final other = tagNamed(clean);
    if (other != null && other.id != t.id) return other;
    t.name = clean;
    _changed(immediate: true);
    return null;
  }

  void setTagColor(Tag t, int colorIndex) {
    t.colorIndex = colorIndex;
    _changed(immediate: true);
  }

  /// Merges [sources] into [target]: notes get [target] instead, and the sources are removed.
  /// Returns an undo function.
  VoidCallback mergeTags(List<Tag> sources, Tag target) {
    final from = sources.where((s) => s.id != target.id).toList();
    final ids = from.map((t) => t.id).toSet();
    final before = {for (final n in notes.where((n) => n.tagIds.any(ids.contains))) n: List.of(n.tagIds)};
    final positions = {for (final t in from) t: tags.indexOf(t)};
    for (final n in before.keys) {
      n.tagIds.removeWhere(ids.contains);
      if (!n.tagIds.contains(target.id)) n.tagIds.add(target.id);
    }
    tags.removeWhere((t) => ids.contains(t.id));
    _changed(immediate: true);
    return () {
      for (final e in positions.entries) {
        tags.insert(e.value.clamp(0, tags.length), e.key);
      }
      for (final e in before.entries) {
        e.key.setTagIdsFrom(e.value);
      }
      _changed(immediate: true);
    };
  }

  /// Deletes a tag from every note; returns an undo function.
  VoidCallback deleteTag(Tag t) {
    final i = tags.indexOf(t);
    final tagged = notes.where((n) => n.tagIds.contains(t.id)).toList();
    tags.remove(t);
    for (final n in tagged) {
      n.tagIds.remove(t.id);
    }
    _changed(immediate: true);
    return () {
      tags.insert(i.clamp(0, tags.length), t);
      for (final n in tagged) {
        if (!n.tagIds.contains(t.id)) n.tagIds.add(t.id);
      }
      _changed(immediate: true);
    };
  }

  /// Groups of tags whose names differ only by case, spacing or punctuation (e.g. "Work",
  /// "work", "work-") — candidates for merging.
  List<List<Tag>> get duplicateTagGroups {
    String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final groups = <String, List<Tag>>{};
    for (final t in tags) {
      groups.putIfAbsent(norm(t.name), () => []).add(t);
    }
    return groups.values.where((g) => g.length > 1).toList();
  }

  void toggleSubtask(TaskItem t, Subtask s) {
    s.done = !s.done;
    _changed(immediate: true);
  }

  /// Deletes a task and returns a function that restores it.
  VoidCallback deleteTask(TaskItem t) {
    final index = tasks.indexOf(t);
    if (index < 0) return () {};
    final removedActivity = activity.where((a) => a.refId == t.id).toList();
    tasks.removeAt(index);
    activity.removeWhere((a) => a.refId == t.id);
    reminders.sync('task:${t.id}', null);
    _changed(immediate: true);
    return () {
      if (tasks.contains(t)) return;
      tasks.insert(index.clamp(0, tasks.length), t);
      activity.addAll(removedActivity);
      _changed(immediate: true);
      _syncTask(t);
    };
  }

  /// Removes all completed tasks; returns a function that restores them.
  VoidCallback clearCompleted() {
    final done = tasks.where((t) => t.done).toList();
    final undos = [for (final t in done) deleteTask(t)];
    return () {
      for (final u in undos.reversed) {
        u();
      }
    };
  }

  bool isOverdue(TaskItem t) => !t.done && t.due != null && _day(t.due!).isBefore(_day(DateTime.now()));
  bool isDueToday(TaskItem t) => !t.done && t.due != null && _day(t.due!) == _day(DateTime.now());

  bool _inView(TaskItem t, TaskView view) {
    final today = _day(DateTime.now());
    return switch (view) {
      TaskView.today => isDueToday(t),
      TaskView.upcoming => !t.done && t.due != null && _day(t.due!).isAfter(today),
      TaskView.overdue => isOverdue(t),
      TaskView.completed => t.done,
      TaskView.all => true,
    };
  }

  /// Number of open tasks in a view (all completed tasks for [TaskView.completed]).
  int countFor(TaskView view) => tasks.where((t) => _inView(t, view) && (view == TaskView.all ? !t.done : true)).length;

  /// Tasks for a view, filtered and sorted.
  List<TaskItem> tasksFor(TaskView view, {TaskFilter filter = const TaskFilter(), TaskSort sort = TaskSort.due}) {
    final list = tasks.where((t) => _inView(t, view) && filter.matches(t)).toList();
    int byDue(TaskItem a, TaskItem b) {
      if (a.due == null && b.due == null) return b.priority.index.compareTo(a.priority.index);
      if (a.due == null) return 1;
      if (b.due == null) return -1;
      final c = a.due!.compareTo(b.due!);
      return c != 0 ? c : b.priority.index.compareTo(a.priority.index);
    }

    if (view == TaskView.completed) {
      return list..sort((a, b) => (b.completedAt ?? b.createdAt).compareTo(a.completedAt ?? a.createdAt));
    }
    list.sort(switch (sort) {
      TaskSort.due => byDue,
      TaskSort.priority => (a, b) {
        final c = b.priority.index.compareTo(a.priority.index);
        return c != 0 ? c : byDue(a, b);
      },
      TaskSort.title => (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      TaskSort.created => (a, b) => b.createdAt.compareTo(a.createdAt),
    });
    // In "All", open tasks come before completed ones.
    if (view == TaskView.all) return [...list.where((t) => !t.done), ...list.where((t) => t.done)];
    return list;
  }

  // ---------- Task ↔ note links ----------

  List<TaskItem> tasksLinkedTo(String noteId) =>
      tasks.where((t) => t.noteIds.contains(noteId)).toList()
        ..sort((a, b) => a.done == b.done ? a.createdAt.compareTo(b.createdAt) : (a.done ? 1 : -1));

  /// Linked notes that still exist and aren't deleted.
  List<Note> linkedNotes(TaskItem t) => t.noteIds.map(note).whereType<Note>().where((n) => !n.isTrashed).toList();

  void linkTaskToNote(TaskItem t, String noteId) {
    if (t.noteIds.contains(noteId)) return;
    t.noteIds.add(noteId);
    _changed(immediate: true);
  }

  void unlinkTaskFromNote(TaskItem t, String noteId) {
    t.noteIds.remove(noteId);
    _changed(immediate: true);
  }

  // ---------- Task categories ----------

  TaskCategory? category(String? id) => id == null ? null : categories.where((c) => c.id == id).firstOrNull;

  TaskCategory createCategory({required String name, String emoji = '🏷️', int colorIndex = 0}) {
    final c = TaskCategory(name: name.trim(), emoji: emoji, colorIndex: colorIndex);
    categories.add(c);
    _changed(immediate: true);
    return c;
  }

  void updateCategory(TaskCategory c, {String? name, String? emoji, int? colorIndex}) {
    if (name != null && name.trim().isNotEmpty) c.name = name.trim();
    if (emoji != null) c.emoji = emoji;
    if (colorIndex != null) c.colorIndex = colorIndex;
    _changed(immediate: true);
  }

  /// Deletes a category (its tasks stay, uncategorised). Returns an undo function.
  VoidCallback deleteCategory(TaskCategory c) {
    final index = categories.indexOf(c);
    final affected = tasks.where((t) => t.categoryId == c.id).toList();
    categories.remove(c);
    for (final t in affected) {
      t.categoryId = null;
    }
    _changed(immediate: true);
    return () {
      categories.insert(index.clamp(0, categories.length), c);
      for (final t in affected) {
        t.categoryId = c.id;
      }
      _changed(immediate: true);
    };
  }

  static const defaultCategories = [
    ('Errands', '🛒', 2),
    ('Calls', '📞', 5),
    ('Home', '🏠', 1),
    ('Health', '🩺', 4),
    ('Finance', '💰', 3),
    ('Learning', '📚', 6),
  ];

  /// Adds the default task categories once (deleted ones aren't recreated).
  void ensureDefaultCategories() {
    if (_defaultCategoriesCreated) return;
    for (final (name, emoji, color) in defaultCategories) {
      if (!categories.any((c) => c.name.toLowerCase() == name.toLowerCase())) {
        categories.add(TaskCategory(name: name, emoji: emoji, colorIndex: color));
      }
    }
    _defaultCategoriesCreated = true;
    _changed(immediate: true);
  }

  // ---------- Collections ----------

  Collection createCollection({
    required String name,
    String emoji = '📁',
    int colorIndex = 0,
    String? parentId,
    CollectionKind kind = CollectionKind.normal,
  }) {
    // Nothing can be nested inside the Archive.
    if (collection(parentId)?.isArchive ?? false) parentId = null;
    final siblings = collections.where((c) => c.parentId == parentId && !c.isArchive);
    final c = Collection(
      id: newId(),
      name: name,
      emoji: emoji,
      colorIndex: colorIndex,
      parentId: parentId,
      kind: kind,
      order: siblings.isEmpty ? 0 : siblings.map((c) => c.order).reduce((a, b) => a > b ? a : b) + 1,
      createdAt: DateTime.now(),
    );
    collections.add(c);
    _log(ActivityKind.collectionCreated, c.id, c.name);
    _changed(immediate: true);
    return c;
  }

  void updateCollection(Collection c, {String? name, String? emoji, int? colorIndex}) {
    if (name != null && name.trim().isNotEmpty) c.name = name.trim();
    if (emoji != null) c.emoji = emoji;
    if (colorIndex != null) c.colorIndex = colorIndex;
    _changed(immediate: true);
  }

  void toggleCollectionFavorite(Collection c) {
    c.favorite = !c.favorite;
    _changed(immediate: true);
  }

  List<Collection> get favoriteCollections =>
      collections.where((c) => c.favorite).toList()..sort((a, b) => pathLabel(a.id).compareTo(pathLabel(b.id)));

  /// Sets how a folder (or the top level, when [c] is null) sorts its contents.
  void setFolderSort(Collection? c, FolderSort sort) {
    if (c == null) {
      if (sort == FolderSort.manual && rootSort != FolderSort.manual) _freezeFolderOrder(null);
      rootSort = sort;
    } else {
      if (sort == FolderSort.manual && c.sort != FolderSort.manual) {
        _freezeFolderOrder(c.id);
        _freezeNoteOrder(c);
      }
      c.sort = sort;
    }
    _changed(immediate: true);
  }

  void _freezeFolderOrder(String? parentId) {
    for (final (i, x) in childrenOf(parentId).indexed) {
      x.order = i.toDouble();
    }
  }

  /// Whether [c] may be moved into [parentId] (not into itself, a descendant, or the Archive).
  bool canMoveCollection(Collection c, String? parentId) {
    if (c.isArchive) return false;
    if (parentId == null) return true;
    if (parentId == c.id) return false;
    final target = collection(parentId);
    if (target == null || target.isArchive) return false;
    return !descendantsOf(c.id).any((d) => d.id == parentId);
  }

  /// Moves a folder (with everything inside it) under [parentId]; null = top level.
  bool moveCollection(Collection c, String? parentId) {
    if (!canMoveCollection(c, parentId)) return false;
    if (c.parentId == parentId) return true;
    final siblings = collections.where((x) => x.parentId == parentId && !x.isArchive && x.id != c.id);
    c.parentId = parentId;
    c.order = siblings.isEmpty ? 0 : siblings.map((x) => x.order).reduce((a, b) => a > b ? a : b) + 1;
    _changed(immediate: true);
    return true;
  }

  /// Drag-and-drop reordering: places [c] before or after [target] among target's siblings.
  bool reorderCollection(Collection c, Collection target, {required bool before}) {
    if (c.id == target.id || target.isArchive || !canMoveCollection(c, target.parentId)) return false;
    final parentId = target.parentId;
    final parent = collection(parentId);
    if (parent == null ? rootSort != FolderSort.manual : parent.sort != FolderSort.manual) {
      _freezeFolderOrder(parentId);
      if (parent == null) {
        rootSort = FolderSort.manual;
      } else {
        parent.sort = FolderSort.manual;
      }
    }
    final siblings = childrenOf(parentId).where((x) => x.id != c.id && !x.isArchive).toList();
    final i = siblings.indexOf(target);
    final prev = before ? (i > 0 ? siblings[i - 1] : null) : target;
    final next = before ? target : (i + 1 < siblings.length ? siblings[i + 1] : null);
    c.parentId = parentId;
    c.order = _between(prev?.order, next?.order);
    _changed(immediate: true);
    return true;
  }

  /// Deletes a folder and its sub-folders.
  ///
  /// With [keepContents], notes and tasks move up to the parent folder. Otherwise notes go to
  /// Recently Deleted and tasks are removed. Returns a function that undoes the deletion.
  VoidCallback deleteCollection(Collection c, {bool keepContents = true}) {
    if (c.isArchive) return () {};
    final removed = [c, ...descendantsOf(c.id)];
    final ids = removed.map((e) => e.id).toSet();
    final noteState = {
      for (final n in notes.where((n) => ids.contains(n.collectionId))) n: (n.collectionId, n.deletedAt),
    };
    final removedTasks = tasks.where((t) => ids.contains(t.collectionId)).toList();
    final taskState = {for (final t in removedTasks) t: t.collectionId};
    final removedActivity = activity.where((a) => ids.contains(a.refId)).toList();

    collections.removeWhere((e) => ids.contains(e.id));
    final now = DateTime.now();
    for (final n in noteState.keys) {
      // Deleted notes keep a valid home in case they're restored from Recently Deleted later.
      n.collectionId = c.parentId;
      if (!keepContents) n.deletedAt ??= now;
    }
    if (keepContents) {
      for (final t in removedTasks) {
        t.collectionId = c.parentId;
      }
    } else {
      tasks.removeWhere(removedTasks.contains);
    }
    activity.removeWhere((a) => ids.contains(a.refId));
    _changed(immediate: true);

    return () {
      collections.addAll(removed.where((r) => !collections.contains(r)));
      for (final e in noteState.entries) {
        e.key.collectionId = e.value.$1;
        e.key.deletedAt = e.value.$2;
      }
      for (final e in taskState.entries) {
        if (!tasks.contains(e.key)) tasks.add(e.key);
        e.key.collectionId = e.value;
      }
      activity.addAll(removedActivity.where((a) => !activity.contains(a)));
      _changed(immediate: true);
    };
  }

  static const defaultCollections = [
    ('Personal', '🌿', 0),
    ('Work', '💼', 1),
    ('Projects', '🚀', 3),
    ('Ideas', '💡', 2),
    ('Study', '🎓', 4),
    ('Journal', '📓', 5),
  ];

  /// Makes sure the default collections exist (once — deleted defaults aren't recreated) and that
  /// the built-in Archive always exists.
  void ensureDefaultCollections() {
    var changed = false;
    if (!_defaultsCreated) {
      for (final (name, emoji, color) in defaultCollections) {
        final exists = collections.any((c) => c.parentId == null && c.name.toLowerCase() == name.toLowerCase());
        if (!exists) {
          createCollection(name: name, emoji: emoji, colorIndex: color);
        }
      }
      _defaultsCreated = true;
      changed = true;
    }
    if (archiveCollection == null) {
      // An existing folder named "Archive" becomes a normal folder; the built-in one is added.
      createCollection(name: 'Archive', emoji: '🗄️', colorIndex: 8, kind: CollectionKind.archive);
      changed = true;
    }
    if (changed) _changed(immediate: true);
  }

  // ---------- Search ----------

  ({List<Note> notes, List<TaskItem> tasks, List<Collection> collections}) search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return (notes: <Note>[], tasks: <TaskItem>[], collections: <Collection>[]);
    return (
      notes: notesByRecent.where((n) => n.title.toLowerCase().contains(q) || n.body.toLowerCase().contains(q)).toList(),
      tasks: tasks.where((t) => t.title.toLowerCase().contains(q) || t.notes.toLowerCase().contains(q)).toList(),
      collections: collections.where((c) => c.name.toLowerCase().contains(q)).toList(),
    );
  }

  // ---------- Starter content ----------

  /// Gives a new workspace the default collections and a few example items.
  void seedStarterContent() {
    ensureDefaultCollections();
    ensureDefaultCategories();
    if (notes.isNotEmpty || tasks.isNotEmpty) return;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    Collection named(String n) => collections.firstWhere((c) => c.name == n, orElse: () => createCollection(name: n));
    final personal = named('Personal');
    final work = named('Work');
    final ideasFolder = named('Ideas');

    final welcome = createNote(
      title: 'Welcome to your workspace',
      emoji: '👋',
      body:
          'This is a calm place for your notes, tasks and ideas.\n\n'
          '# Getting started\n'
          '- Tap + anywhere to capture something new\n'
          '- Pin notes you return to often\n'
          '- Star favorites to find them from Home\n'
          '- Long-press Home sections to customize your dashboard\n',
      collectionId: personal.id,
    );
    welcome.pinned = true;

    final ideas = createNote(
      title: 'Ideas',
      emoji: '💡',
      body: 'A running list of things worth exploring.\n\n- Weekend trip to the coast\n- Learn to make sourdough',
      collectionId: ideasFolder.id,
    );
    ideas.favorite = true;

    final q1 = createNote(
      title: 'Q1 planning',
      emoji: '🎯',
      body: '# Goals\n- Ship the redesign\n- Hire two engineers\n\n# Risks\n- Timeline is tight',
      collectionId: work.id,
    );

    String? cat(String name) => categories.where((c) => c.name == name).firstOrNull?.id;
    createTask(
      title: 'Review this week\'s priorities',
      due: today,
      priority: TaskPriority.high,
      collectionId: work.id,
      noteIds: [q1.id],
    );
    createTask(title: 'Water the plants', due: today, collectionId: personal.id, categoryId: cat('Home'));
    createTask(
      title: 'Call the dentist',
      due: today.add(const Duration(days: 1)),
      reminder: today.add(const Duration(days: 1, hours: 10)),
      priority: TaskPriority.medium,
      collectionId: personal.id,
      categoryId: cat('Calls'),
    );
    createTask(
      title: 'Prepare team sync agenda',
      due: today.add(const Duration(days: 2)),
      reminder: today.add(const Duration(days: 2, hours: 9)),
      priority: TaskPriority.urgent,
      collectionId: work.id,
      subtasks: [
        Subtask(title: 'Collect updates from the team', done: true),
        Subtask(title: 'Draft the agenda'),
        Subtask(title: 'Share before the meeting'),
      ],
      noteIds: [q1.id],
    );
    createTask(
      title: 'Buy groceries',
      due: today.add(const Duration(days: 3)),
      categoryId: cat('Errands'),
      subtasks: [
        Subtask(title: 'Oat milk'),
        Subtask(title: 'Coffee beans'),
        Subtask(title: 'Basil'),
      ],
    );
    _changed(immediate: true);
  }
}

/// The workspace file parsed into model objects. Plain data, so it can be built on a
/// background isolate and handed over without copying.
class ParsedWorkspace {
  ParsedWorkspace._(Map<String, Object?> j) {
    List<Map<String, Object?>> list(String k) => ((j[k] as List?) ?? const []).cast<Map<String, Object?>>();
    final rawNotes = list('notes');
    notes = rawNotes.map(Note.fromJson).toList();
    tasks = list('tasks').map(TaskItem.fromJson).toList();
    collections = list('collections').map(Collection.fromJson).toList();
    activity = list('activity').map(Activity.fromJson).toList();
    categories = list('categories').map(TaskCategory.fromJson).toList();
    tags = list('tags').map(Tag.fromJson).toList();
    syncState = (j['sync'] as Map?)?.cast<String, Object?>() ?? {};
    templates = list('templates').map(NoteTemplate.fromJson).toList();
    searches = list('searches').map(SavedSearch.fromJson).toList();
    defaultCategories = j['defaultCategories'] == true;
    defaultCollections = j['defaultCollections'] == true;
    rootSort = FolderSort.values.asNameMap()[j['rootSort']] ?? FolderSort.manual;
    unknown = {
      for (final e in j.entries)
        if (!WorkspaceStore._knownSections.contains(e.key)) e.key: e.value,
    };
    // Notes from before the block editor are re-saved in the new format.
    needsResave = rawNotes.any((n) => n['blocks'] == null && n['locked'] != true);
  }

  /// Throws if [raw] isn't a readable workspace.
  factory ParsedWorkspace.parse(String raw) => ParsedWorkspace._(jsonDecode(raw) as Map<String, Object?>);

  late final List<Note> notes;
  late final List<TaskItem> tasks;
  late final List<Collection> collections;
  late final List<Activity> activity;
  late final List<TaskCategory> categories;
  late final List<Tag> tags;
  late final Map<String, Object?> syncState;
  late final List<NoteTemplate> templates;
  late final List<SavedSearch> searches;
  late final bool defaultCategories;
  late final bool defaultCollections;
  late final FolderSort rootSort;
  late final Map<String, Object?> unknown;
  late final bool needsResave;
}
