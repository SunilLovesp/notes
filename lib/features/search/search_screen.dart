import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../navigation.dart';
import '../../state/settings_store.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/items.dart';
import '../tags/tag_widgets.dart';
import '../templates/templates_screen.dart';
import 'search_engine.dart';
import 'smart_lists.dart';

/// Global offline search with operators (tag:, folder:, type:, is:), filters, suggestions,
/// recent searches and highlighted matches.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.initialQuery = '', this.initialOptions});

  /// Filters to start with (e.g. from a smart list).
  final SearchOptions? initialOptions;

  final String initialQuery;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final _query = TextEditingController(text: widget.initialQuery);
  final _focus = FocusNode();
  late SearchOptions _options = widget.initialOptions ?? const SearchOptions();

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _setQuery(String q) {
    _query.value = TextEditingValue(
      text: q,
      selection: TextSelection.collapsed(offset: q.length),
    );
    _focus.requestFocus();
  }

  /// Replaces the word being typed with a suggestion.
  void _applySuggestion(String s) {
    Haptics.selection();
    final text = _query.text;
    final cut = text.lastIndexOf(' ') + 1;
    _setQuery('${text.substring(0, cut)}$s${s.endsWith(':') ? '' : ' '}');
  }

  void _apply(SavedSearch s) {
    setState(() => _options = optionsOf(s));
    _setQuery(s.query);
  }

  void _remember() => context.read<SettingsStore>().addRecentSearch(_query.text);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final settings = context.watch<SettingsStore>();
    final engine = SearchEngine(store);
    final parsed = SearchQuery.parse(_query.text);
    final results = engine.run(parsed, _options);
    final suggestions = engine.suggestions(_query.text);
    final idle = parsed.isEmpty && !_options.pinned && !_options.favorite;

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.page - 4, 8, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: CupertinoSearchTextField(
                      controller: _query,
                      focusNode: _focus,
                      autofocus: widget.initialQuery.isEmpty,
                      placeholder: 'Search, or try tag: folder: type: is:',
                      style: AppType.body.copyWith(color: c.ink),
                      backgroundColor: c.fill,
                      autocorrect: false,
                      onSubmitted: (_) => _remember(),
                    ),
                  ),
                  if (!idle)
                    CupertinoButton(
                      padding: const EdgeInsets.only(left: 8),
                      minimumSize: const Size(36, 44),
                      onPressed: () => saveSmartList(context, _query.text, _options),
                      child: Semantics(
                        label: 'Save as smart list',
                        excludeSemantics: true,
                        child: Icon(CupertinoIcons.bookmark, size: 22, color: c.accent),
                      ),
                    ),
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    onPressed: () => Navigator.pop(context),
                    child: Text('Cancel', style: AppType.body.copyWith(color: c.accent)),
                  ),
                ],
              ),
            ),
            _filterBar(context),
            if (suggestions.isNotEmpty) _suggestionBar(context, suggestions),
            Expanded(
              child: idle
                  ? _idle(context, store, settings)
                  : results.total == 0
                  ? ListView(
                      children: [
                        const SizedBox(height: 60),
                        EmptyState(
                          icon: CupertinoIcons.search,
                          title: 'No results',
                          message: _options.isActive || parsed.hasOperators
                              ? 'Try removing a filter.'
                              : 'Nothing matches "${_query.text.trim()}".',
                        ),
                      ],
                    )
                  : _results(context, store, results, parsed),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- Filters ----------

  Widget _filterBar(BuildContext context) {
    final c = context.colors;
    Widget chip(String label, bool selected, VoidCallback onTap, {IconData? icon}) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Semantics(
        selected: selected,
        button: true,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: () {
            Haptics.selection();
            onTap();
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? c.accentSoft : c.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: selected ? c.accent : c.cardBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 13, color: selected ? c.accent : c.inkSecondary),
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  style: AppType.footnote.copyWith(
                    color: selected ? c.accent : c.ink,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 6, AppSpace.page, 6),
        children: [
          chip('All', _options.types.isEmpty, () => setState(() => _options = _options.copyWith(types: {}))),
          for (final t in SearchType.values)
            chip(t.label, _options.types.contains(t), () {
              setState(() => _options = _options.copyWith(types: _options.types.contains(t) ? {} : {t}));
            }),
          Container(width: 1, margin: const EdgeInsets.fromLTRB(4, 6, 10, 6), color: c.separator),
          chip(_options.date.label, _options.date != DateRange.any, _pickDate, icon: CupertinoIcons.calendar),
          chip(
            'Pinned',
            _options.pinned,
            () => setState(() => _options = _options.copyWith(pinned: !_options.pinned)),
            icon: CupertinoIcons.pin,
          ),
          chip(
            'Favorites',
            _options.favorite,
            () => setState(() => _options = _options.copyWith(favorite: !_options.favorite)),
            icon: CupertinoIcons.star,
          ),
        ],
      ),
    );
  }

  Future<void> _pickDate() async {
    final r = await showCupertinoModalPopup<DateRange>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Last edited or due'),
        actions: [
          for (final d in DateRange.values)
            CupertinoActionSheetAction(
              isDefaultAction: d == _options.date,
              onPressed: () => Navigator.pop(ctx, d),
              child: Text(d.label),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
      ),
    );
    if (r != null) setState(() => _options = _options.copyWith(date: r));
  }

  Widget _suggestionBar(BuildContext context, List<String> suggestions) {
    final c = context.colors;
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 2, AppSpace.page, 6),
        children: [
          for (final s in suggestions)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Pressable(
                semanticLabel: 'Suggestion $s',
                onTap: () => _applySuggestion(s),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(8)),
                  child: Text(
                    s,
                    style: AppType.footnote.copyWith(color: c.inkSecondary, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ---------- Idle: recent searches and examples ----------

  Widget _idle(BuildContext context, WorkspaceStore store, SettingsStore settings) {
    final c = context.colors;
    final examples = [
      if (store.tags.isNotEmpty)
        'tag:${store.tags.first.name.contains(' ') ? '"${store.tags.first.name}"' : store.tags.first.name}',
      'is:pinned',
      'type:task is:open',
      if (store.rootCollections.isNotEmpty) 'folder:${store.rootCollections.first.name.toLowerCase()}',
      'is:favorite',
    ];
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        if (store.savedSearches.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 16, 8, 4),
            child: Text('SMART LISTS', style: AppType.overline.copyWith(color: c.inkTertiary)),
          ),
          for (final s in store.savedSearches) SmartListRow(search: s, onOpen: () => _apply(s)),
        ],
        if (settings.recentSearches.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 16, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text('RECENT', style: AppType.overline.copyWith(color: c.inkTertiary)),
                ),
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(44, 30),
                  onPressed: settings.clearRecentSearches,
                  child: Text('Clear', style: AppType.footnote.copyWith(color: c.accent)),
                ),
              ],
            ),
          ),
          for (final r in settings.recentSearches)
            Semantics(
              button: true,
              label: 'Search $r',
              child: InkWell(
                onTap: () => _setQuery(r),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpace.page, 4, 8, 4),
                  child: Row(
                    children: [
                      Icon(CupertinoIcons.clock, size: 16, color: c.inkTertiary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(r, style: AppType.body.copyWith(color: c.ink)),
                      ),
                      Semantics(
                        label: 'Remove $r',
                        button: true,
                        excludeSemantics: true,
                        child: CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(40, 40),
                          onPressed: () => settings.removeRecentSearch(r),
                          child: Icon(CupertinoIcons.xmark, size: 13, color: c.inkTertiary),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 20, AppSpace.page, 8),
          child: Text('TRY', style: AppType.overline.copyWith(color: c.inkTertiary)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in examples)
                Pressable(
                  semanticLabel: 'Example search $e',
                  onTap: () => _setQuery('$e '),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: c.card,
                      borderRadius: BorderRadius.circular(AppRadius.chip),
                      border: Border.all(color: c.cardBorder),
                    ),
                    child: Text(
                      e,
                      style: AppType.subhead.copyWith(color: c.ink, fontWeight: FontWeight.w500),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (store.notesByRecent.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 24, AppSpace.page, 4),
            child: Text('RECENTLY EDITED', style: AppType.overline.copyWith(color: c.inkTertiary)),
          ),
          for (final n in store.notesByRecent.take(5)) NoteRow(note: n),
        ],
      ],
    );
  }

  // ---------- Results ----------

  Widget _results(BuildContext context, WorkspaceStore store, SearchResults r, SearchQuery q) {
    final c = context.colors;
    final terms = q.terms;
    Widget header(String t, int n) => Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 18, AppSpace.page, 4),
      child: Semantics(
        header: true,
        child: Text('${t.toUpperCase()}  ·  $n', style: AppType.overline.copyWith(color: c.inkTertiary)),
      ),
    );

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 6, AppSpace.page, 0),
            child: Text(
              '${r.total} ${r.total == 1 ? 'result' : 'results'}',
              style: AppType.footnote.copyWith(color: c.inkSecondary),
            ),
          ),
        ),
        if (r.notes.isNotEmpty) ...[
          header('Notes', r.notes.length),
          for (final h in r.notes)
            _NoteHitRow(
              hit: h,
              terms: terms,
              onOpen: () {
                _remember();
                openNote(context, h.note);
              },
            ),
        ],
        if (r.tasks.isNotEmpty) ...[
          header('Tasks', r.tasks.length),
          for (final t in r.tasks) _TaskHitRow(task: t, terms: terms, onOpen: _remember),
        ],
        if (r.folders.isNotEmpty) ...[
          header('Folders', r.folders.length),
          for (final f in r.folders)
            _SimpleHit(
              leading: ItemGlyph(emoji: f.emoji, size: 34, tint: collectionColor(context, f.colorIndex)),
              title: f.name,
              subtitle: f.parentId == null ? '${store.itemCount(f.id)} items' : 'In ${store.pathLabel(f.parentId)}',
              terms: terms,
              onTap: () {
                _remember();
                final nav = Navigator.of(context)..pop();
                openCollection(nav.context, f);
              },
            ),
        ],
        if (r.tags.isNotEmpty) ...[
          header('Tags', r.tags.length),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.page, vertical: 6),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in r.tags)
                  TagChip(
                    tag: t,
                    trailing: '${store.tagUsage(t)}',
                    onTap: () => _setQuery('tag:${t.name.contains(' ') ? '"${t.name}"' : t.name} '),
                  ),
              ],
            ),
          ),
        ],
        if (r.templates.isNotEmpty) ...[
          header('Templates', r.templates.length),
          for (final t in r.templates)
            _SimpleHit(
              leading: ItemGlyph(emoji: t.emoji, size: 34),
              title: t.name,
              subtitle: t.description,
              terms: terms,
              onTap: () {
                _remember();
                showTemplatePreview(context, t);
              },
            ),
        ],
      ],
    );
  }
}

/// Text with every occurrence of [terms] highlighted.
class HighlightedText extends StatelessWidget {
  const HighlightedText(this.text, {super.key, required this.terms, required this.style, this.maxLines});

  final String text;
  final List<String> terms;
  final TextStyle style;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lower = text.toLowerCase();
    final marks = List.filled(text.length, false);
    for (final t in terms.where((t) => t.isNotEmpty)) {
      var i = lower.indexOf(t);
      while (i >= 0) {
        for (var k = i; k < i + t.length && k < marks.length; k++) {
          marks[k] = true;
        }
        i = lower.indexOf(t, i + t.length);
      }
    }
    final spans = <TextSpan>[];
    var start = 0;
    for (var i = 1; i <= text.length; i++) {
      if (i == text.length || marks[i] != marks[start]) {
        spans.add(
          TextSpan(
            text: text.substring(start, i),
            style: marks[start]
                ? TextStyle(
                    backgroundColor: c.accent.withValues(alpha: 0.22),
                    fontWeight: FontWeight.w700,
                    color: c.ink,
                  )
                : null,
          ),
        );
        start = i;
      }
    }
    return Text.rich(
      TextSpan(style: style, children: spans),
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}

class _NoteHitRow extends StatelessWidget {
  const _NoteHitRow({required this.hit, required this.terms, required this.onOpen});

  final NoteHit hit;
  final List<String> terms;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.read<WorkspaceStore>();
    final n = hit.note;
    final col = store.collection(n.collectionId);
    final tags = store.tagsOf(n);
    return Pressable(
      onTap: onOpen,
      scale: 0.985,
      semanticLabel: '${n.displayTitle}. ${hit.snippet}',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.page, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ItemGlyph(emoji: n.emoji),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: HighlightedText(
                          n.displayTitle,
                          terms: terms,
                          maxLines: 1,
                          style: AppType.headline.copyWith(color: c.ink),
                        ),
                      ),
                      if (n.pinned) Icon(CupertinoIcons.pin_fill, size: 13, color: c.inkTertiary),
                      if (n.favorite) ...[
                        const SizedBox(width: 4),
                        Icon(CupertinoIcons.star_fill, size: 13, color: c.sand),
                      ],
                    ],
                  ),
                  if (hit.snippet.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    HighlightedText(
                      hit.snippet,
                      terms: terms,
                      maxLines: 2,
                      style: AppType.subhead.copyWith(color: c.inkSecondary),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(Fmt.ago(n.updatedAt), style: AppType.caption.copyWith(color: c.inkTertiary)),
                      if (col != null) MetaChip(label: '${col.emoji} ${col.name}'),
                      for (final t in tags.take(3)) TagChip(tag: t, small: true),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TaskHitRow extends StatelessWidget {
  const _TaskHitRow({required this.task, required this.terms, required this.onOpen});

  final TaskItem task;
  final List<String> terms;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.read<WorkspaceStore>();
    return Padding(
      padding: const EdgeInsets.only(left: AppSpace.page - 12, right: AppSpace.page),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TaskCheckbox(done: task.done, priority: task.priority, onChanged: () => store.toggleTask(task)),
          Expanded(
            child: Pressable(
              semanticLabel: task.title,
              onTap: () {
                onOpen();
                openTask(context, task);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    HighlightedText(
                      task.title,
                      terms: terms,
                      style: AppType.body.copyWith(
                        color: task.done ? c.inkTertiary : c.ink,
                        decoration: task.done ? TextDecoration.lineThrough : null,
                        height: 1.25,
                      ),
                    ),
                    if (task.due != null && !task.done) ...[
                      const SizedBox(height: 4),
                      MetaChip(label: Fmt.relativeDay(task.due!), icon: CupertinoIcons.calendar),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SimpleHit extends StatelessWidget {
  const _SimpleHit({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.terms,
    required this.onTap,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final List<String> terms;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: onTap,
      scale: 0.985,
      semanticLabel: '$title. $subtitle',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.page, vertical: 8),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HighlightedText(
                    title,
                    terms: terms,
                    maxLines: 1,
                    style: AppType.headline.copyWith(color: c.ink),
                  ),
                  if (subtitle.isNotEmpty)
                    HighlightedText(
                      subtitle,
                      terms: terms,
                      maxLines: 1,
                      style: AppType.footnote.copyWith(color: c.inkSecondary),
                    ),
                ],
              ),
            ),
            Icon(CupertinoIcons.chevron_forward, size: 15, color: c.inkTertiary),
          ],
        ),
      ),
    );
  }
}
