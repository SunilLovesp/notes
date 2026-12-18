import 'dart:math';

import '../editor/block.dart';

final _rand = Random();

/// Short, collision-resistant id that is good enough for local-first data.
String newId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_rand.nextInt(1 << 32).toRadixString(36)}';

DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String);

class Note {
  Note({
    required this.id,
    this.title = '',
    List<Block>? blocks,
    String? body,
    this.emoji,
    this.collectionId,
    this.pinned = false,
    this.favorite = false,
    this.archived = false,
    this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
    this.scrollOffset = 0,
    this.order = 0,
    List<String>? tagIds,
    this.reminder,
    this.reminderRepeat = RepeatRule.none,
    this.locked = false,
    this.cipher,
    List<String>? lockedFiles,
    Map<String, Object?>? extra,
  }) : tagIds = tagIds ?? [],
       lockedFiles = lockedFiles ?? [],
       extra = extra ?? {},
       blocks = blocks ?? (body == null || body.isEmpty ? <Block>[] : parseMarkdown(body));

  final String id;
  String title;

  /// The note's content. The editor mutates this list in place and then calls
  /// `WorkspaceStore.noteContentChanged` so caches are refreshed and the note is saved.
  final List<Block> blocks;
  String? emoji;
  String? collectionId;
  bool pinned;
  bool favorite;
  bool archived;

  /// Set when the note is in Recently Deleted. Notes are purged 30 days after this date.
  DateTime? deletedAt;
  final DateTime createdAt;
  DateTime updatedAt;

  /// Where the reader left off, restored when the note is reopened.
  double scrollOffset;

  /// Position inside its folder when the folder is sorted manually.
  double order;

  /// Tags on this note (ids into the workspace's tag list).
  final List<String> tagIds;

  /// Locked notes keep their content encrypted ([cipher]); [blocks] is empty unless the note
  /// has been unlocked for this session.
  bool locked;
  String? cipher;

  /// Stored names of attachments inside a locked note, so they aren't cleaned up as unused
  /// while the content is encrypted. (Names are random ids; they reveal nothing.)
  final List<String> lockedFiles;

  /// Locked and not currently decrypted.
  bool get sealed => locked && blocks.isEmpty && cipher != null;

  /// When to remind the user about this note, and how it repeats.
  DateTime? reminder;
  RepeatRule reminderRepeat;

  bool get isTrashed => deletedAt != null;

  String? _bodyCache;

  /// Plain Markdown rendering of the blocks, used for previews, search and copying.
  String get body => locked ? '' : (_bodyCache ??= blocksToMarkdown(blocks));

  String? _searchCache;

  /// Lower-cased [body], cached for search.
  String get searchBody => _searchCache ??= body.toLowerCase();

  /// Call after mutating [blocks].
  void contentChanged() {
    _bodyCache = null;
    _searchCache = null;
  }

  void setTagIdsFrom(List<String> ids) {
    tagIds
      ..clear()
      ..addAll(ids);
  }

  void replaceContent(List<Block> next) {
    blocks
      ..clear()
      ..addAll(next);
    contentChanged();
  }

  /// Visible in the main lists (not archived and not deleted).
  bool get isActive => !archived && deletedAt == null;

  String get displayTitle => title.trim().isEmpty ? 'Untitled' : title.trim();

  /// First non-empty line of the body, used as a preview under the title.
  String get preview {
    for (final line in body.split('\n')) {
      final t = line.replaceFirst(RegExp(r'^\s*(#+|[-*>▸]|\d+\.|\[[ x]\])\s*'), '').trim();
      if (t.isNotEmpty) return t;
    }
    return '';
  }

  bool get isEmpty => !locked && title.trim().isEmpty && blocks.every((b) => b.isEmpty);

  /// Fields this version doesn't know about (written by a newer version of the app, e.g. future
  /// AI-derived data), kept so that saving or syncing from this version doesn't erase them.
  /// Dropped when the note is locked, because they may describe its content.
  final Map<String, Object?> extra;

  static const _knownKeys = {
    'id', 'title', 'locked', 'cipher', 'files', 'blocks', 'body', 'scroll', 'order', 'tags', //
    'reminder', 'repeat', 'emoji', 'collectionId', 'pinned', 'favorite', 'archived', 'deletedAt',
    'createdAt', 'updatedAt',
  };

  Map<String, Object?> toJson() => {
    if (!locked) ...extra,
    'id': id,
    'title': title,
    // A locked note is saved only in encrypted form.
    if (locked) ...{
      'locked': true,
      'cipher': cipher,
      'files': lockedFiles,
    } else
      'blocks': blocks.map((b) => b.toJson()).toList(),
    if (scrollOffset > 0) 'scroll': scrollOffset,
    if (order != 0) 'order': order,
    if (tagIds.isNotEmpty) 'tags': tagIds,
    if (reminder != null) 'reminder': reminder!.toIso8601String(),
    if (reminderRepeat != RepeatRule.none) 'repeat': reminderRepeat.name,
    'emoji': emoji,
    'collectionId': collectionId,
    'pinned': pinned,
    'favorite': favorite,
    'archived': archived,
    'deletedAt': deletedAt?.toIso8601String(),
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory Note.fromJson(Map<String, Object?> j) => Note(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    // Notes saved before the block editor only have a plain-text body.
    blocks: (j['blocks'] as List?)?.cast<Map<String, Object?>>().map(Block.fromJson).toList(),
    body: j['body'] as String?,
    scrollOffset: (j['scroll'] as num?)?.toDouble() ?? 0,
    order: (j['order'] as num?)?.toDouble() ?? 0,
    tagIds: ((j['tags'] as List?) ?? const []).cast<String>().toList(),
    reminder: _date(j['reminder']),
    reminderRepeat: RepeatRule.values.asNameMap()[j['repeat']] ?? RepeatRule.none,
    locked: j['locked'] == true,
    cipher: j['cipher'] as String?,
    lockedFiles: ((j['files'] as List?) ?? const []).cast<String>().toList(),
    emoji: j['emoji'] as String?,
    collectionId: j['collectionId'] as String?,
    pinned: j['pinned'] as bool? ?? false,
    favorite: j['favorite'] as bool? ?? false,
    archived: j['archived'] as bool? ?? false,
    deletedAt: _date(j['deletedAt']),
    createdAt: _date(j['createdAt'])!,
    updatedAt: _date(j['updatedAt'])!,
    extra: j['locked'] == true
        ? null
        : {
            for (final e in j.entries)
              if (!_knownKeys.contains(e.key)) e.key: e.value,
          },
  );
}

enum NoteSort {
  modified('Last edited'),
  created('Date created'),
  titleAsc('Title A–Z'),
  titleDesc('Title Z–A');

  const NoteSort(this.label);
  final String label;

  void apply(List<Note> notes) {
    int byTitle(Note a, Note b) => a.displayTitle.toLowerCase().compareTo(b.displayTitle.toLowerCase());
    switch (this) {
      case NoteSort.modified:
        notes.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      case NoteSort.created:
        notes.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      case NoteSort.titleAsc:
        notes.sort(byTitle);
      case NoteSort.titleDesc:
        notes.sort((a, b) => byTitle(b, a));
    }
  }
}

enum NoteLayout { list, grid }

enum TaskPriority {
  none('None'),
  low('Low'),
  medium('Medium'),
  high('High'),
  urgent('Urgent');

  const TaskPriority(this.label);
  final String label;
}

/// A checklist item inside a task.
class Subtask {
  Subtask({String? id, required this.title, this.done = false}) : id = id ?? newId();

  final String id;
  String title;
  bool done;

  Subtask copy() => Subtask(id: id, title: title, done: done);

  Map<String, Object?> toJson() => {'id': id, 'title': title, if (done) 'done': true};

  factory Subtask.fromJson(Map<String, Object?> j) =>
      Subtask(id: j['id'] as String?, title: j['title'] as String? ?? '', done: j['done'] == true);
}

/// A colour-coded label describing what kind of task something is (Errands, Calls…).
class TaskCategory {
  TaskCategory({String? id, required this.name, this.emoji = '🏷️', this.colorIndex = 0}) : id = id ?? newId();

  final String id;
  String name;
  String emoji;

  /// Index into the text palette (`TextPalette.colors`).
  int colorIndex;

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'emoji': emoji, 'color': colorIndex};

  factory TaskCategory.fromJson(Map<String, Object?> j) => TaskCategory(
    id: j['id'] as String?,
    name: j['name'] as String? ?? '',
    emoji: j['emoji'] as String? ?? '🏷️',
    colorIndex: j['color'] as int? ?? 0,
  );
}

class TaskItem {
  TaskItem({
    required this.id,
    required this.title,
    this.notes = '',
    this.done = false,
    this.due,
    this.reminder,
    this.priority = TaskPriority.none,
    this.collectionId,
    this.categoryId,
    List<Subtask>? subtasks,
    List<String>? noteIds,
    required this.createdAt,
    this.completedAt,
    this.repeat = RepeatRule.none,
  }) : subtasks = subtasks ?? [],
       noteIds = noteIds ?? [];

  final String id;
  String title;
  String notes;
  bool done;
  DateTime? due;
  DateTime? reminder;
  TaskPriority priority;
  String? collectionId;
  String? categoryId;
  final List<Subtask> subtasks;

  /// Notes this task is linked to.
  final List<String> noteIds;
  final DateTime createdAt;
  DateTime? completedAt;

  /// Repeating tasks move to their next occurrence when completed.
  RepeatRule repeat;

  int get subtasksDone => subtasks.where((s) => s.done).length;

  TaskItem copy() => TaskItem(
    id: id,
    title: title,
    notes: notes,
    done: done,
    due: due,
    reminder: reminder,
    priority: priority,
    collectionId: collectionId,
    categoryId: categoryId,
    subtasks: subtasks.map((s) => s.copy()).toList(),
    noteIds: List.of(noteIds),
    createdAt: createdAt,
    completedAt: completedAt,
    repeat: repeat,
  );

  /// Copies every editable field from [other] (used when saving an edited copy).
  void assignFrom(TaskItem other) {
    title = other.title;
    notes = other.notes;
    done = other.done;
    due = other.due;
    reminder = other.reminder;
    priority = other.priority;
    collectionId = other.collectionId;
    categoryId = other.categoryId;
    subtasks
      ..clear()
      ..addAll(other.subtasks.map((s) => s.copy()));
    noteIds
      ..clear()
      ..addAll(other.noteIds);
    completedAt = other.completedAt;
    repeat = other.repeat;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'notes': notes,
    'done': done,
    'due': due?.toIso8601String(),
    'reminder': reminder?.toIso8601String(),
    'priority': priority.name,
    'collectionId': collectionId,
    'categoryId': ?categoryId,
    if (subtasks.isNotEmpty) 'subtasks': subtasks.map((s) => s.toJson()).toList(),
    if (noteIds.isNotEmpty) 'noteIds': noteIds,
    if (repeat != RepeatRule.none) 'repeat': repeat.name,
    'createdAt': createdAt.toIso8601String(),
    'completedAt': completedAt?.toIso8601String(),
  };

  factory TaskItem.fromJson(Map<String, Object?> j) => TaskItem(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    notes: j['notes'] as String? ?? '',
    done: j['done'] as bool? ?? false,
    due: _date(j['due']),
    reminder: _date(j['reminder']),
    priority: TaskPriority.values.asNameMap()[j['priority']] ?? TaskPriority.none,
    collectionId: j['collectionId'] as String?,
    categoryId: j['categoryId'] as String?,
    subtasks: ((j['subtasks'] as List?) ?? const []).cast<Map<String, Object?>>().map(Subtask.fromJson).toList(),
    noteIds: ((j['noteIds'] as List?) ?? const []).cast<String>().toList(),
    repeat: RepeatRule.values.asNameMap()[j['repeat']] ?? RepeatRule.none,
    createdAt: _date(j['createdAt'])!,
    completedAt: _date(j['completedAt']),
  );
}

/// The five task views.
enum TaskView {
  today('Today'),
  upcoming('Upcoming'),
  overdue('Overdue'),
  completed('Completed'),
  all('All');

  const TaskView(this.label);
  final String label;
}

/// Narrows a task view. Empty sets / nulls mean "any".
class TaskFilter {
  const TaskFilter({this.priorities = const {}, this.categoryId, this.collectionId, this.linkedToNotes = false});

  final Set<TaskPriority> priorities;
  final String? categoryId;
  final String? collectionId;
  final bool linkedToNotes;

  bool get isActive => priorities.isNotEmpty || categoryId != null || collectionId != null || linkedToNotes;

  bool matches(TaskItem t) =>
      (priorities.isEmpty || priorities.contains(t.priority)) &&
      (categoryId == null || t.categoryId == categoryId) &&
      (collectionId == null || t.collectionId == collectionId) &&
      (!linkedToNotes || t.noteIds.isNotEmpty);

  TaskFilter copyWith({
    Set<TaskPriority>? priorities,
    String? Function()? categoryId,
    String? Function()? collectionId,
    bool? linkedToNotes,
  }) => TaskFilter(
    priorities: priorities ?? this.priorities,
    categoryId: categoryId != null ? categoryId() : this.categoryId,
    collectionId: collectionId != null ? collectionId() : this.collectionId,
    linkedToNotes: linkedToNotes ?? this.linkedToNotes,
  );
}

enum TaskSort {
  due('Due date'),
  priority('Priority'),
  title('Title'),
  created('Recently added');

  const TaskSort(this.label);
  final String label;
}

/// How a folder orders its sub-folders and notes.
enum FolderSort {
  manual('Manual'),
  name('Name'),
  edited('Last edited'),
  created('Date created');

  const FolderSort(this.label);
  final String label;
}

/// Built-in collections with special behaviour.
enum CollectionKind {
  normal,

  /// Shows archived notes. Moving a note here archives it; it can't be deleted, moved or nested.
  archive,
}

/// A collection (folder) groups notes and tasks. Folders can be nested to any depth.
class Collection {
  Collection({
    required this.id,
    required this.name,
    this.emoji = '📁',
    this.colorIndex = 0,
    this.parentId,
    this.favorite = false,
    this.order = 0,
    this.sort = FolderSort.manual,
    this.kind = CollectionKind.normal,
    required this.createdAt,
  });

  final String id;
  String name;
  String emoji;
  int colorIndex;
  String? parentId;
  bool favorite;

  /// Position among siblings when the parent is sorted manually.
  double order;

  /// How this folder sorts its own contents.
  FolderSort sort;
  final CollectionKind kind;
  final DateTime createdAt;

  bool get isArchive => kind == CollectionKind.archive;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'emoji': emoji,
    'colorIndex': colorIndex,
    'parentId': parentId,
    if (favorite) 'favorite': true,
    'order': order,
    'sort': sort.name,
    if (kind != CollectionKind.normal) 'kind': kind.name,
    'createdAt': createdAt.toIso8601String(),
  };

  factory Collection.fromJson(Map<String, Object?> j) => Collection(
    id: j['id'] as String,
    name: j['name'] as String,
    emoji: j['emoji'] as String? ?? '📁',
    colorIndex: j['colorIndex'] as int? ?? 0,
    parentId: j['parentId'] as String?,
    favorite: j['favorite'] == true,
    order: (j['order'] as num?)?.toDouble() ?? 0,
    sort: FolderSort.values.asNameMap()[j['sort']] ?? FolderSort.manual,
    kind: CollectionKind.values.asNameMap()[j['kind']] ?? CollectionKind.normal,
    createdAt: _date(j['createdAt'])!,
  );
}

/// How a reminder (or a repeating task) recurs.
enum RepeatRule {
  none('Never'),
  daily('Every day'),
  weekdays('Weekdays'),
  weekly('Every week'),
  monthly('Every month'),
  yearly('Every year');

  const RepeatRule(this.label);
  final String label;

  /// The first occurrence strictly after [from], keeping the time of day.
  DateTime next(DateTime from) {
    DateTime addMonths(DateTime d, int m) {
      final y = d.year + (d.month - 1 + m) ~/ 12;
      final mo = (d.month - 1 + m) % 12 + 1;
      final lastDay = DateTime(y, mo + 1, 0).day;
      return DateTime(y, mo, d.day.clamp(1, lastDay), d.hour, d.minute);
    }

    switch (this) {
      case RepeatRule.none:
        return from;
      case RepeatRule.daily:
        return DateTime(from.year, from.month, from.day + 1, from.hour, from.minute);
      case RepeatRule.weekdays:
        var d = DateTime(from.year, from.month, from.day + 1, from.hour, from.minute);
        while (d.weekday > DateTime.friday) {
          d = DateTime(d.year, d.month, d.day + 1, d.hour, d.minute);
        }
        return d;
      case RepeatRule.weekly:
        return DateTime(from.year, from.month, from.day + 7, from.hour, from.minute);
      case RepeatRule.monthly:
        return addMonths(from, 1);
      case RepeatRule.yearly:
        return addMonths(from, 12);
    }
  }
}

/// A label on notes. Names are unique ignoring case.
class Tag {
  Tag({String? id, required this.name, this.colorIndex = 4}) : id = id ?? newId();

  final String id;
  String name;

  /// Index into the text palette (`TextPalette.colors`).
  int colorIndex;

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'color': colorIndex};

  factory Tag.fromJson(Map<String, Object?> j) =>
      Tag(id: j['id'] as String?, name: j['name'] as String? ?? '', colorIndex: j['color'] as int? ?? 4);
}

/// A note template: built in, or saved by the user from a note.
class NoteTemplate {
  NoteTemplate({
    String? id,
    required this.name,
    required this.emoji,
    required this.description,
    this.title = '',
    required this.blocks,
    this.builtIn = false,
    this.category = 'Custom',
    this.premium = false,
  }) : id = id ?? newId();

  final String id;
  String name;
  String emoji;
  String description;

  /// Title for new notes; `{{date}}` becomes today's date.
  String title;
  final List<Block> blocks;
  final bool builtIn;
  final String category;

  /// Built-in advanced template that's part of Notes Plus. The user's own templates never are.
  final bool premium;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'emoji': emoji,
    'description': description,
    'title': title,
    'blocks': blocks.map((b) => b.toJson()).toList(),
  };

  factory NoteTemplate.fromJson(Map<String, Object?> j) => NoteTemplate(
    id: j['id'] as String?,
    name: j['name'] as String? ?? 'Template',
    emoji: j['emoji'] as String? ?? '📄',
    description: j['description'] as String? ?? '',
    title: j['title'] as String? ?? '',
    blocks: ((j['blocks'] as List?) ?? const []).cast<Map<String, Object?>>().map(Block.fromJson).toList(),
  );
}

enum ActivityKind { noteCreated, noteEdited, taskCreated, taskCompleted, collectionCreated }

class Activity {
  Activity({required this.kind, required this.refId, required this.label, required this.at});

  final ActivityKind kind;
  final String refId;
  final String label;
  final DateTime at;

  Map<String, Object?> toJson() => {'kind': kind.name, 'refId': refId, 'label': label, 'at': at.toIso8601String()};

  factory Activity.fromJson(Map<String, Object?> j) => Activity(
    kind: ActivityKind.values.asNameMap()[j['kind']] ?? ActivityKind.noteEdited,
    refId: j['refId'] as String,
    label: j['label'] as String? ?? '',
    at: _date(j['at'])!,
  );
}

/// Sections of the Home dashboard. Users can reorder and hide them.
enum DashboardSection {
  quickCreate('Quick create', 'Shortcuts for new notes, tasks and more'),
  todayTasks("Today's tasks", 'Due today and overdue'),
  pinned('Pinned', 'Notes you pinned'),
  recent('Recently edited', 'Your latest notes'),
  favorites('Favorites', 'Notes you starred'),
  reminders('Upcoming reminders', 'The next reminders on your list'),
  collections('Collections', 'Folders and collections'),
  templates('Templates', 'Start from a template'),
  activity('Recent activity', 'What changed lately'),
  writingStats('Writing stats', 'Your notes and tasks over the past week', premium: true),
  weekAgenda('This week', 'Due tasks and reminders for the next 7 days', premium: true),
  rediscover('Rediscover', 'A note from your past, a new one each day', premium: true);

  const DashboardSection(this.title, this.subtitle, {this.premium = false});
  final String title;
  final String subtitle;

  /// Extra widgets that are part of Notes Plus.
  final bool premium;
}

/// A saved search ("smart list"): a query plus filters, re-run live whenever it's opened.
class SavedSearch {
  SavedSearch({
    String? id,
    required this.name,
    required this.query,
    List<String>? types,
    this.date = 'any',
    this.pinned = false,
    this.favorite = false,
  }) : id = id ?? newId(),
       types = types ?? [];

  final String id;
  String name;
  String query;

  /// Filter values by name (see `SearchOptions`).
  List<String> types;
  String date;
  bool pinned;
  bool favorite;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'query': query,
    if (types.isNotEmpty) 'types': types,
    if (date != 'any') 'date': date,
    if (pinned) 'pinned': true,
    if (favorite) 'favorite': true,
  };

  factory SavedSearch.fromJson(Map<String, Object?> j) => SavedSearch(
    id: j['id'] as String?,
    name: j['name'] as String? ?? 'Smart list',
    query: j['query'] as String? ?? '',
    types: ((j['types'] as List?) ?? const []).cast<String>(),
    date: j['date'] as String? ?? 'any',
    pinned: j['pinned'] == true,
    favorite: j['favorite'] == true,
  );

  void assignFrom(SavedSearch o) {
    name = o.name;
    query = o.query;
    types = List.of(o.types);
    date = o.date;
    pinned = o.pinned;
    favorite = o.favorite;
  }
}
