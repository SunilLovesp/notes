import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../editor/rich_text.dart';
import '../../models/models.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/emoji_picker.dart';
import '../notes/note_actions.dart';

/// Lists task categories with create, edit and delete (with Undo).
Future<void> showCategoriesManager(BuildContext context) =>
    showAppSheet(context, expand: true, builder: (_) => const _CategoriesManager());

class _CategoriesManager extends StatelessWidget {
  const _CategoriesManager();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final br = Theme.of(context).brightness;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text('Categories', style: AppType.title2.copyWith(color: c.ink)),
              ),
              CupertinoButton(
                onPressed: () => editCategory(context, null),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(CupertinoIcons.plus, size: 18, color: c.accent),
                    const SizedBox(width: 4),
                    Text('New', style: AppType.body.copyWith(color: c.accent)),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 12),
          child: Text(
            'Label tasks by what kind of work they are.',
            style: AppType.subhead.copyWith(color: c.inkSecondary),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              if (store.categories.isEmpty)
                const EmptyHint(icon: CupertinoIcons.tag, message: 'No categories yet.')
              else
                GroupedSection(
                  children: [
                    for (final cat in store.categories)
                      Dismissible(
                        key: ValueKey(cat.id),
                        direction: DismissDirection.endToStart,
                        background: Container(
                          color: Theme.of(context).colorScheme.error,
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 20),
                          child: const Icon(CupertinoIcons.trash, color: Colors.white),
                        ),
                        onDismissed: (_) {
                          Haptics.heavy();
                          final undo = store.deleteCategory(cat);
                          showUndoToast(context, 'Category deleted', undo);
                        },
                        child: GroupedRow(
                          icon: CupertinoIcons.tag_fill,
                          iconColor: TextPalette.colors[cat.colorIndex % 9].text(br),
                          title: '${cat.emoji}  ${cat.name}',
                          value: '${store.tasks.where((t) => t.categoryId == cat.id && !t.done).length}',
                          onTap: () => editCategory(context, cat),
                        ),
                      ),
                  ],
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
                child: Text(
                  'Swipe left to delete. Tasks in a deleted category are kept.',
                  style: AppType.footnote.copyWith(color: c.inkTertiary),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Creates (when [cat] is null) or edits a category.
Future<void> editCategory(BuildContext context, TaskCategory? cat) =>
    showAppSheet(context, builder: (_) => _CategoryEditor(category: cat));

class _CategoryEditor extends StatefulWidget {
  const _CategoryEditor({this.category});
  final TaskCategory? category;

  @override
  State<_CategoryEditor> createState() => _CategoryEditorState();
}

class _CategoryEditorState extends State<_CategoryEditor> {
  late final _name = TextEditingController(text: widget.category?.name);
  late String _emoji = widget.category?.emoji ?? '🏷️';
  late int _color = widget.category?.colorIndex ?? 4;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final store = context.read<WorkspaceStore>();
    if (widget.category == null) {
      store.createCategory(name: name, emoji: _emoji, colorIndex: _color);
    } else {
      store.updateCategory(widget.category!, name: name, emoji: _emoji, colorIndex: _color);
    }
    Haptics.medium();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final br = Theme.of(context).brightness;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.category == null ? 'New category' : 'Edit category',
              style: AppType.title3.copyWith(color: c.ink),
            ),
            const SizedBox(height: 16),
            AppCard(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Pressable(
                    semanticLabel: 'Change icon, currently $_emoji',
                    onTap: () async {
                      final e = await pickEmoji(context);
                      if (e != null && e.isNotEmpty) setState(() => _emoji = e);
                    },
                    child: Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: TextPalette.colors[_color].background(br),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(_emoji, style: const TextStyle(fontSize: 22)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _name,
                      autofocus: widget.category == null,
                      textCapitalization: TextCapitalization.words,
                      style: AppType.headline.copyWith(color: c.ink, fontSize: 18),
                      decoration: const InputDecoration(hintText: 'Name', isCollapsed: true),
                      onSubmitted: (_) => _save(),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final (i, p) in TextPalette.colors.indexed)
                  Semantics(
                    button: true,
                    selected: i == _color,
                    label: p.name,
                    excludeSemantics: true,
                    child: GestureDetector(
                      onTap: () {
                        Haptics.selection();
                        setState(() => _color = i);
                      },
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: p.text(br),
                          shape: BoxShape.circle,
                          border: Border.all(color: i == _color ? c.ink : Colors.transparent, width: 2.5),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 24),
            PrimaryButton(
              label: widget.category == null ? 'Create' : 'Save',
              onPressed: _name.text.trim().isEmpty ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}
