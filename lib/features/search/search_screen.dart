import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../navigation.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/items.dart';

/// Global search across notes, tasks and collections.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final q = _query.text;
    final r = store.search(q);
    final hasResults = r.notes.isNotEmpty || r.tasks.isNotEmpty || r.collections.isNotEmpty;

    Widget header(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 20, AppSpace.page, 6),
      child: Semantics(
        header: true,
        child: Text(t.toUpperCase(), style: AppType.overline.copyWith(color: c.inkTertiary)),
      ),
    );

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.page - 4, 8, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: CupertinoSearchTextField(
                      controller: _query,
                      autofocus: true,
                      placeholder: 'Search notes, tasks, collections',
                      style: AppType.body.copyWith(color: c.ink),
                      backgroundColor: c.fill,
                      onChanged: (_) => setState(() {}),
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
            Expanded(
              child: ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.only(bottom: 40),
                children: [
                  if (q.trim().isEmpty) ...[
                    header('Recently edited'),
                    for (final n in store.notesByRecent.take(6)) NoteRow(note: n),
                  ] else if (!hasResults)
                    Padding(
                      padding: const EdgeInsets.only(top: 60),
                      child: EmptyState(
                        icon: CupertinoIcons.search,
                        title: 'No results',
                        message: 'Nothing matches "${q.trim()}".',
                      ),
                    )
                  else ...[
                    if (r.collections.isNotEmpty) ...[
                      header('Collections'),
                      for (final col in r.collections)
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
                          leading: ItemGlyph(emoji: col.emoji, tint: collectionColor(context, col.colorIndex)),
                          title: Text(col.name, style: AppType.headline.copyWith(color: c.ink)),
                          onTap: () {
                            final nav = Navigator.of(context)..pop();
                            openCollection(nav.context, col);
                          },
                        ),
                    ],
                    if (r.notes.isNotEmpty) ...[header('Notes'), for (final n in r.notes) NoteRow(note: n)],
                    if (r.tasks.isNotEmpty) ...[header('Tasks'), for (final t in r.tasks) TaskRow(task: t)],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
