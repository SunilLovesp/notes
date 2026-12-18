import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../editor/rich_text.dart';
import '../../models/models.dart';
import '../../navigation.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/large_title_page.dart';
import '../notes/note_actions.dart';
import 'tag_widgets.dart';

/// Tag management: rename, recolour, delete, and merge duplicates.
class TagsScreen extends StatefulWidget {
  const TagsScreen({super.key});

  @override
  State<TagsScreen> createState() => _TagsScreenState();
}

class _TagsScreenState extends State<TagsScreen> {
  bool _selecting = false;
  final _selected = <String>{};

  Future<void> _merge(List<Tag> tags) async {
    final store = context.read<WorkspaceStore>();
    final target = await showCupertinoModalPopup<Tag>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Merge into'),
        message: const Text('Notes with any of these tags will get the one you choose. The others are removed.'),
        actions: [
          for (final t in tags)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(ctx, t),
              child: Text('#${t.name}  (${store.tagUsage(t)})'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
      ),
    );
    if (target == null || !mounted) return;
    Haptics.medium();
    final undo = store.mergeTags(tags, target);
    setState(() {
      _selecting = false;
      _selected.clear();
    });
    showUndoToast(context, 'Merged into #${target.name}', undo);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final tags = [...store.tags]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final dupes = store.duplicateTagGroups;
    _selected.removeWhere((id) => store.tag(id) == null);

    return LargeTitlePage(
      title: _selecting ? '${_selected.length} Selected' : 'Tags',
      previousPageTitle: 'Back',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (tags.length > 1)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              onPressed: () => setState(() {
                _selecting = !_selecting;
                _selected.clear();
              }),
              child: Text(_selecting ? 'Done' : 'Select'),
            ),
          if (!_selecting)
            NavIconButton(icon: CupertinoIcons.plus, label: 'New tag', onPressed: () => _editTag(context, null)),
        ],
      ),
      slivers: [
        if (dupes.isNotEmpty && !_selecting)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.page, 12, AppSpace.page, 0),
              child: AppCard(
                color: c.accentSoft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(CupertinoIcons.arrow_merge, size: 18, color: c.accent),
                        const SizedBox(width: 8),
                        Text('Possible duplicates', style: AppType.headline.copyWith(color: c.ink)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final g in dupes)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [for (final t in g) TagChip(tag: t, small: true)],
                              ),
                            ),
                            CupertinoButton(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              minimumSize: const Size(44, 32),
                              onPressed: () => _merge(g),
                              child: Text(
                                'Merge',
                                style: AppType.subhead.copyWith(color: c.accent, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
        if (tags.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: CupertinoIcons.tag,
              title: 'No tags yet',
              message: 'Add tags to notes from the editor, or create one here.',
              action: SizedBox(
                width: 200,
                child: PrimaryButton(label: 'New tag', onPressed: () => _editTag(context, null)),
              ),
            ),
          )
        else
          SliverToBoxAdapter(
            child: GroupedSection(
              children: [
                for (final t in tags)
                  GroupedRow(
                    icon: _selecting
                        ? (_selected.contains(t.id) ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle)
                        : CupertinoIcons.tag_fill,
                    iconColor: _selecting ? c.accent : tagColor(context, t),
                    title: t.name,
                    value: '${store.tagUsage(t)}',
                    onTap: () {
                      if (_selecting) {
                        setState(() => _selected.contains(t.id) ? _selected.remove(t.id) : _selected.add(t.id));
                      } else {
                        _editTag(context, t);
                      }
                    },
                  ),
              ],
            ),
          ),
        if (_selecting)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
              child: PrimaryButton(
                label: _selected.length < 2 ? 'Select two or more to merge' : 'Merge ${_selected.length} tags',
                icon: CupertinoIcons.arrow_merge,
                onPressed: _selected.length < 2
                    ? null
                    : () => _merge(_selected.map(store.tag).whereType<Tag>().toList()),
              ),
            ),
          ),
      ],
    );
  }
}

/// Creates (when [tag] is null) or edits a tag.
Future<void> _editTag(BuildContext context, Tag? tag) => showAppSheet(context, builder: (_) => _TagEditor(tag: tag));

class _TagEditor extends StatefulWidget {
  const _TagEditor({this.tag});
  final Tag? tag;

  @override
  State<_TagEditor> createState() => _TagEditorState();
}

class _TagEditorState extends State<_TagEditor> {
  late final _name = TextEditingController(text: widget.tag?.name);
  late int _color = widget.tag?.colorIndex ?? 4;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() => _error = null));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final store = context.read<WorkspaceStore>();
    final name = _name.text.trim();
    if (name.isEmpty) return;
    if (widget.tag == null) {
      if (store.tagNamed(name) != null) {
        setState(() => _error = '#$name already exists.');
        return;
      }
      store.createTag(name, colorIndex: _color);
    } else {
      final t = widget.tag!;
      final clash = store.renameTag(t, name);
      if (clash != null) {
        // Renaming onto an existing tag: offer to merge them instead.
        final merge = await showCupertinoDialog<bool>(
          context: context,
          builder: (ctx) => CupertinoAlertDialog(
            title: Text('#${clash.name} already exists'),
            content: Text(
              'Merge #${t.name} into #${clash.name}? Notes tagged #${t.name} will be tagged #${clash.name}.',
            ),
            actions: [
              CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              CupertinoDialogAction(
                isDefaultAction: true,
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Merge'),
              ),
            ],
          ),
        );
        if (merge != true || !mounted) return;
        final nav = Navigator.of(context);
        final undo = store.mergeTags([t], clash);
        nav.pop();
        showUndoToast(nav.context, 'Merged into #${clash.name}', undo);
        return;
      }
      store.setTagColor(t, _color);
    }
    Haptics.medium();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final br = Theme.of(context).brightness;
    final t = widget.tag;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t == null ? 'New tag' : 'Edit tag', style: AppType.title3.copyWith(color: c.ink)),
            const SizedBox(height: 16),
            CupertinoTextField(
              controller: _name,
              autofocus: t == null,
              prefix: Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Text('#', style: AppType.body.copyWith(color: c.inkTertiary)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              decoration: BoxDecoration(
                color: c.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.cardBorder),
              ),
              style: AppType.headline.copyWith(color: c.ink),
              autocorrect: false,
              onSubmitted: (_) => _save(),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 4),
                child: Text(_error!, style: AppType.footnote.copyWith(color: Theme.of(context).colorScheme.error)),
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
            PrimaryButton(label: t == null ? 'Create' : 'Save', onPressed: _name.text.trim().isEmpty ? null : _save),
            if (t != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: CupertinoButton(
                      onPressed: () {
                        final nav = Navigator.of(context)..pop();
                        openSearch(nav.context, query: 'tag:${t.name.contains(' ') ? '"${t.name}"' : t.name} ');
                      },
                      child: Text('Show notes', style: AppType.body.copyWith(color: c.accent)),
                    ),
                  ),
                  Expanded(
                    child: CupertinoButton(
                      onPressed: () {
                        final store = context.read<WorkspaceStore>();
                        final nav = Navigator.of(context)..pop();
                        Haptics.heavy();
                        final undo = store.deleteTag(t);
                        showUndoToast(nav.context, 'Tag deleted', undo);
                      },
                      child: Text('Delete', style: AppType.body.copyWith(color: Theme.of(context).colorScheme.error)),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
