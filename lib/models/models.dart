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
  }) : blocks = blocks ?? (body == null || body.isEmpty ? <Block>[] : parseMarkdown(body));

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

  bool get isTrashed => deletedAt != null;

  String? _bodyCache;

  /// Plain Markdown rendering of the blocks, used for previews, search and copying.
  String get body => _bodyCache ??= blocksToMarkdown(blocks);

  /// Call after mutating [blocks].
  void contentChanged() => _bodyCache = null;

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

  bool get isEmpty => title.trim().isEmpty && blocks.every((b) => b.isEmpty);

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'blocks': blocks.map((b) => b.toJson()).toList(),
    if (scrollOffset > 0) 'scroll': scrollOffset,
    if (order != 0) 'order': order,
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
    emoji: j['emoji'] as String?,
    collectionId: j['collectionId'] as String?,
    pinned: j['pinned'] as bool? ?? false,
    favorite: j['favorite'] as bool? ?? false,
    archived: j['archived'] as bool? ?? false,
    deletedAt: _date(j['deletedAt']),
    createdAt: _date(j['createdAt'])!,
    updatedAt: _date(j['updatedAt'])!,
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

enum TaskPriority { none, low, medium, high }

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
    required this.createdAt,
    this.completedAt,
  });

  final String id;
  String title;
  String notes;
  bool done;
  DateTime? due;
  DateTime? reminder;
  TaskPriority priority;
  String? collectionId;
  final DateTime createdAt;
  DateTime? completedAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'notes': notes,
    'done': done,
    'due': due?.toIso8601String(),
    'reminder': reminder?.toIso8601String(),
    'priority': priority.name,
    'collectionId': collectionId,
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
    createdAt: _date(j['createdAt'])!,
    completedAt: _date(j['completedAt']),
  );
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

class NoteTemplate {
  const NoteTemplate({
    required this.id,
    required this.name,
    required this.emoji,
    required this.description,
    required this.body,
  });

  final String id;
  final String name;
  final String emoji;
  final String description;
  final String body;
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
  activity('Recent activity', 'What changed lately');

  const DashboardSection(this.title, this.subtitle);
  final String title;
  final String subtitle;
}
