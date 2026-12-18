import '../../models/models.dart';
import '../../state/workspace_store.dart';

enum SearchType {
  note('Notes', ['note', 'notes']),
  task('Tasks', ['task', 'tasks', 'todo']),
  folder('Folders', ['folder', 'folders', 'collection', 'collections']),
  tag('Tags', ['tag', 'tags']),
  template('Templates', ['template', 'templates']);

  const SearchType(this.label, this.aliases);
  final String label;
  final List<String> aliases;

  static SearchType? parse(String v) => SearchType.values.where((t) => t.aliases.contains(v.toLowerCase())).firstOrNull;
}

enum DateRange {
  any('Any time'),
  today('Today'),
  week('Past 7 days'),
  month('Past 30 days');

  const DateRange(this.label);
  final String label;

  bool contains(DateTime d) {
    final now = DateTime.now();
    final from = switch (this) {
      DateRange.any => null,
      DateRange.today => DateTime(now.year, now.month, now.day),
      DateRange.week => now.subtract(const Duration(days: 7)),
      DateRange.month => now.subtract(const Duration(days: 30)),
    };
    return from == null || !d.isBefore(from);
  }
}

/// A parsed search: free-text terms plus `tag:`, `folder:`, `type:` and `is:` operators.
class SearchQuery {
  SearchQuery({
    this.terms = const [],
    this.tags = const [],
    this.folders = const [],
    this.types = const {},
    this.isFlags = const {},
  });

  /// Lower-cased words that must all appear.
  final List<String> terms;
  final List<String> tags;
  final List<String> folders;
  final Set<SearchType> types;

  /// pinned, favorite, done, open
  final Set<String> isFlags;

  bool get hasOperators => tags.isNotEmpty || folders.isNotEmpty || types.isNotEmpty || isFlags.isNotEmpty;
  bool get isEmpty => terms.isEmpty && !hasOperators;

  static final _token = RegExp(r'(\w+):(?:"([^"]*)"|(\S+))|#(\S+)|"([^"]*)"|(\S+)');

  static const _isAliases = {
    'pinned': 'pinned',
    'pin': 'pinned',
    'favorite': 'favorite',
    'favourite': 'favorite',
    'fav': 'favorite',
    'starred': 'favorite',
    'done': 'done',
    'completed': 'done',
    'complete': 'done',
    'open': 'open',
    'todo': 'open',
  };

  factory SearchQuery.parse(String raw) {
    final terms = <String>[], tags = <String>[], folders = <String>[], types = <SearchType>{}, flags = <String>{};
    for (final m in _token.allMatches(raw)) {
      final op = m.group(1)?.toLowerCase();
      final value = (m.group(2) ?? m.group(3))?.toLowerCase();
      if (op != null && value != null && value.isNotEmpty) {
        switch (op) {
          case 'tag' || 'tags':
            tags.add(value.replaceAll('#', ''));
            continue;
          case 'folder' || 'collection' || 'in':
            folders.add(value);
            continue;
          case 'type':
            final t = SearchType.parse(value);
            if (t != null) types.add(t);
            continue;
          case 'is':
            final f = _isAliases[value];
            if (f != null) flags.add(f);
            continue;
        }
        terms.add('$op:$value');
        continue;
      }
      if (m.group(4) != null) {
        tags.add(m.group(4)!.toLowerCase());
      } else if (m.group(5) != null) {
        if (m.group(5)!.trim().isNotEmpty) terms.add(m.group(5)!.toLowerCase());
      } else if (m.group(6) != null) {
        terms.add(m.group(6)!.toLowerCase());
      }
    }
    return SearchQuery(terms: terms, tags: tags, folders: folders, types: types, isFlags: flags);
  }
}

/// Filters chosen with the chips on the search screen (combined with the query's operators).
class SearchOptions {
  const SearchOptions({this.types = const {}, this.date = DateRange.any, this.pinned = false, this.favorite = false});
  final Set<SearchType> types;
  final DateRange date;
  final bool pinned;
  final bool favorite;

  SearchOptions copyWith({Set<SearchType>? types, DateRange? date, bool? pinned, bool? favorite}) => SearchOptions(
    types: types ?? this.types,
    date: date ?? this.date,
    pinned: pinned ?? this.pinned,
    favorite: favorite ?? this.favorite,
  );

  bool get isActive => types.isNotEmpty || date != DateRange.any || pinned || favorite;
}

class NoteHit {
  NoteHit(this.note, this.score, [this._terms = const []]);
  final Note note;
  final int score;
  final List<String> _terms;

  /// A short excerpt of the body around the first match. Built only when a row is shown, so
  /// broad searches over thousands of notes stay fast.
  late final String snippet = SearchEngine._snippet(note.body, _terms);
}

class SearchResults {
  SearchResults({
    this.notes = const [],
    this.tasks = const [],
    this.folders = const [],
    this.tags = const [],
    this.templates = const [],
  });

  final List<NoteHit> notes;
  final List<TaskItem> tasks;
  final List<Collection> folders;
  final List<Tag> tags;
  final List<NoteTemplate> templates;

  int get total => notes.length + tasks.length + folders.length + tags.length + templates.length;
}

/// Offline search across the workspace.
class SearchEngine {
  SearchEngine(this.store);
  final WorkspaceStore store;

  SearchResults run(SearchQuery q, [SearchOptions o = const SearchOptions()]) {
    if (q.isEmpty && !o.pinned && !o.favorite) return SearchResults();
    final types = q.types.isNotEmpty ? q.types : o.types;
    bool want(SearchType t) => types.isEmpty || types.contains(t);
    final flags = {...q.isFlags, if (o.pinned) 'pinned', if (o.favorite) 'favorite'};
    final taskOnlyFlags = flags.intersection({'done', 'open'});
    final noteFlags = flags.intersection({'pinned', 'favorite'});

    // Folder operator matches a folder by name and everything nested inside it.
    Set<String>? folderScope;
    if (q.folders.isNotEmpty) {
      folderScope = {};
      for (final f in store.collections) {
        if (q.folders.any((v) => f.name.toLowerCase() == v || f.name.toLowerCase().startsWith(v))) {
          folderScope.add(f.id);
          folderScope.addAll(store.descendantsOf(f.id).map((d) => d.id));
        }
      }
    }
    bool inScope(String? collectionId) => folderScope == null || folderScope.contains(collectionId);
    bool matchesAll(String haystack) => q.terms.every(haystack.contains);

    // Notes
    final notes = <NoteHit>[];
    if (want(SearchType.note) && taskOnlyFlags.isEmpty) {
      for (final n in store.notesByRecent) {
        if (noteFlags.contains('pinned') && !n.pinned) continue;
        if (noteFlags.contains('favorite') && !n.favorite) continue;
        if (!inScope(n.collectionId)) continue;
        if (!o.date.contains(n.updatedAt)) continue;
        final tagNames = store.tagsOf(n).map((t) => t.name.toLowerCase()).toList();
        if (q.tags.any((t) => !tagNames.contains(t))) continue;
        final title = n.title.toLowerCase();
        final body = n.searchBody;
        if (!q.terms.every((t) => title.contains(t) || body.contains(t) || tagNames.any((g) => g.contains(t)))) {
          continue;
        }
        var score = 0;
        for (final t in q.terms) {
          if (title.startsWith(t)) score += 6;
          if (title.contains(t)) score += 4;
          if (body.contains(t)) score += 1;
          if (tagNames.contains(t)) score += 2;
        }
        if (n.pinned) score += 1;
        notes.add(NoteHit(n, score, q.terms));
      }
      notes.sort(
        (a, b) => b.score != a.score ? b.score.compareTo(a.score) : b.note.updatedAt.compareTo(a.note.updatedAt),
      );
    }

    // Tasks (tag: matches the task's category)
    final tasks = <TaskItem>[];
    if (want(SearchType.task) && noteFlags.isEmpty) {
      for (final t in store.tasks) {
        if (taskOnlyFlags.contains('done') && !t.done) continue;
        if (taskOnlyFlags.contains('open') && t.done) continue;
        if (!inScope(t.collectionId)) continue;
        if (!o.date.contains(t.due ?? t.createdAt)) continue;
        final cat = store.category(t.categoryId)?.name.toLowerCase();
        if (q.tags.any((tag) => tag != cat)) continue;
        final hay = [t.title, t.notes, ...t.subtasks.map((s) => s.title), cat ?? ''].join('\n').toLowerCase();
        if (!matchesAll(hay)) continue;
        tasks.add(t);
      }
      tasks.sort((a, b) {
        if (a.done != b.done) return a.done ? 1 : -1;
        final at = q.terms.any(a.title.toLowerCase().contains), bt = q.terms.any(b.title.toLowerCase().contains);
        if (at != bt) return at ? -1 : 1;
        return b.createdAt.compareTo(a.createdAt);
      });
    }

    // Folders
    final folders = <Collection>[];
    if (want(SearchType.folder) && q.tags.isEmpty && taskOnlyFlags.isEmpty && !noteFlags.contains('pinned')) {
      for (final f in store.collections) {
        if (noteFlags.contains('favorite') && !f.favorite) continue;
        if (folderScope != null && !folderScope.contains(f.id)) continue;
        if (q.terms.isEmpty && folderScope == null && !noteFlags.contains('favorite')) continue;
        if (!matchesAll(f.name.toLowerCase())) continue;
        folders.add(f);
      }
    }

    // Tags
    final tags = <Tag>[];
    if (want(SearchType.tag) && q.terms.isNotEmpty && flags.isEmpty && q.folders.isEmpty) {
      tags.addAll(store.tags.where((t) => matchesAll(t.name.toLowerCase())));
    }
    if (want(SearchType.tag) && q.tags.isNotEmpty && q.terms.isEmpty && types.contains(SearchType.tag)) {
      tags.addAll(store.tags.where((t) => q.tags.contains(t.name.toLowerCase())));
    }

    // Templates
    final templates = <NoteTemplate>[];
    if (want(SearchType.template) && q.terms.isNotEmpty && !q.hasOperators && !o.pinned && !o.favorite) {
      templates.addAll(store.templates.where((t) => matchesAll('${t.name}\n${t.description}'.toLowerCase())));
    } else if (types.contains(SearchType.template) && q.terms.isEmpty) {
      templates.addAll(store.templates);
    }

    return SearchResults(notes: notes, tasks: tasks, folders: folders, tags: tags, templates: templates);
  }

  /// ~120 characters of [body] around the first matching term, on one line.
  static String _snippet(String body, List<String> terms) {
    // Drop Markdown line markers (headings, bullets, checkboxes, quotes) so snippets read naturally.
    final plain = body
        .split('\n')
        .map((l) => l.replaceFirst(RegExp(r'^\s*(#+|[-*>▸]|\d+\.|\[[ xX]?\])\s*'), ''))
        .where((l) => l.trim().isNotEmpty)
        .join(' · ');
    final flat = plain.replaceAll(RegExp(r'\s+'), ' ').trim();
    final lower = flat.toLowerCase();
    var at = -1;
    for (final t in terms) {
      final i = lower.indexOf(t);
      if (i >= 0 && (at < 0 || i < at)) at = i;
    }
    if (at < 0) return flat.length > 120 ? '${flat.substring(0, 120)}…' : flat;
    final start = (at - 40).clamp(0, flat.length);
    final end = (at + 80).clamp(0, flat.length);
    return '${start > 0 ? '…' : ''}${flat.substring(start, end)}${end < flat.length ? '…' : ''}';
  }

  /// Suggestions for the last word being typed: operators, tag and folder names.
  List<String> suggestions(String raw) {
    final lastSpace = raw.lastIndexOf(' ');
    final token = raw.substring(lastSpace + 1).toLowerCase();
    if (token.isEmpty) return const [];
    String quote(String v) => v.contains(' ') ? '"$v"' : v;
    final out = <String>[];
    final colon = token.indexOf(':');
    if (colon > 0) {
      final op = token.substring(0, colon);
      final v = token.substring(colon + 1).replaceAll('"', '');
      switch (op) {
        case 'tag':
          out.addAll(store.tags.where((t) => t.name.toLowerCase().startsWith(v)).map((t) => 'tag:${quote(t.name)}'));
          out.addAll(
            store.categories.where((c) => c.name.toLowerCase().startsWith(v)).map((c) => 'tag:${quote(c.name)}'),
          );
        case 'folder' || 'in' || 'collection':
          out.addAll(
            store.collections.where((c) => c.name.toLowerCase().startsWith(v)).map((c) => 'folder:${quote(c.name)}'),
          );
        case 'type':
          out.addAll(SearchType.values.map((t) => 'type:${t.aliases.first}').where((s) => s.startsWith(token)));
        case 'is':
          out.addAll(['is:pinned', 'is:favorite', 'is:open', 'is:done'].where((s) => s.startsWith(token)));
      }
    } else {
      out.addAll(['tag:', 'folder:', 'type:', 'is:'].where((s) => s.startsWith(token) && s != token));
      if (token.startsWith('#')) {
        final v = token.substring(1);
        out.addAll(store.tags.where((t) => t.name.toLowerCase().startsWith(v)).map((t) => 'tag:${quote(t.name)}'));
      } else {
        out.addAll(store.tags.where((t) => t.name.toLowerCase().startsWith(token)).map((t) => 'tag:${quote(t.name)}'));
        out.addAll(
          store.collections.where((c) => c.name.toLowerCase().startsWith(token)).map((c) => 'folder:${quote(c.name)}'),
        );
      }
    }
    return out.toSet().take(8).toList();
  }
}
