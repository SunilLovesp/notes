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
import 'tags_screen.dart';

Color tagColor(BuildContext context, Tag t) =>
    TextPalette.colors[t.colorIndex % TextPalette.colors.length].text(Theme.of(context).brightness);
Color tagBackground(BuildContext context, Tag t) =>
    TextPalette.colors[t.colorIndex % TextPalette.colors.length].background(Theme.of(context).brightness);

/// A coloured "#tag" pill.
class TagChip extends StatelessWidget {
  const TagChip({super.key, required this.tag, this.small = false, this.trailing, this.onTap, this.selected = false});

  final Tag tag;
  final bool small;
  final String? trailing;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final fg = tagColor(context, tag);
    final chip = Container(
      padding: EdgeInsets.symmetric(horizontal: small ? 7 : 10, vertical: small ? 3 : 6),
      decoration: BoxDecoration(
        color: tagBackground(context, tag),
        borderRadius: BorderRadius.circular(small ? 6 : 8),
        border: Border.all(color: selected ? fg : Colors.transparent, width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              '#${tag.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: (small ? AppType.caption : AppType.footnote).copyWith(color: fg, fontWeight: FontWeight.w600),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 6),
            Text(trailing!, style: AppType.caption.copyWith(color: fg.withValues(alpha: 0.7))),
          ],
        ],
      ),
    );
    if (onTap == null) {
      return Semantics(
        label: 'Tag ${tag.name}',
        child: ExcludeSemantics(child: chip),
      );
    }
    return Pressable(onTap: onTap, semanticLabel: 'Tag ${tag.name}', child: chip);
  }
}

/// Chooses tags: search, toggle and create in one field. [onChanged] receives the new selection
/// immediately after every change.
Future<void> showTagPicker(
  BuildContext context, {
  required Set<String> selected,
  required ValueChanged<Set<String>> onChanged,
  String title = 'Tags',
}) => showAppSheet(
  context,
  expand: true,
  builder: (_) => _TagPicker(selected: selected, onChanged: onChanged, title: title),
);

class _TagPicker extends StatefulWidget {
  const _TagPicker({required this.selected, required this.onChanged, required this.title});

  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final String title;

  @override
  State<_TagPicker> createState() => _TagPickerState();
}

class _TagPickerState extends State<_TagPicker> {
  late final Set<String> _selected = {...widget.selected};
  final _query = TextEditingController();

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _toggle(Tag t) {
    Haptics.selection();
    setState(() => _selected.contains(t.id) ? _selected.remove(t.id) : _selected.add(t.id));
    widget.onChanged({..._selected});
  }

  void _create() {
    final name = _query.text.trim().replaceAll(RegExp(r'^#+'), '');
    if (name.isEmpty) return;
    final t = context.read<WorkspaceStore>().createTag(name);
    Haptics.medium();
    setState(() => _selected.add(t.id));
    widget.onChanged({..._selected});
    _query.clear();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final q = _query.text.trim().replaceAll(RegExp(r'^#+'), '').toLowerCase();
    final tags = store.tags.where((t) => t.name.toLowerCase().contains(q)).toList()
      ..sort((a, b) {
        final sa = _selected.contains(a.id), sb = _selected.contains(b.id);
        if (sa != sb) return sa ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final exact = q.isNotEmpty && store.tagNamed(q) != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, 8, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(widget.title, style: AppType.title2.copyWith(color: c.ink)),
              ),
              CupertinoButton(
                onPressed: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => const TagsScreen())),
                child: Text('Manage', style: AppType.body.copyWith(color: c.inkSecondary)),
              ),
              CupertinoButton(
                onPressed: () => Navigator.pop(context),
                child: Text(
                  'Done',
                  style: AppType.body.copyWith(color: c.accent, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 8),
          child: CupertinoTextField(
            controller: _query,
            autofocus: store.tags.isEmpty,
            placeholder: 'Search or create a tag',
            prefix: Padding(
              padding: const EdgeInsets.only(left: 10),
              child: Text('#', style: AppType.body.copyWith(color: c.inkTertiary)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(10)),
            style: AppType.body.copyWith(color: c.ink),
            textInputAction: TextInputAction.done,
            autocorrect: false,
            onSubmitted: (_) => exact ? _toggle(store.tagNamed(q)!) : _create(),
          ),
        ),
        Expanded(
          child: Material(
            type: MaterialType.transparency,
            child: ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                if (q.isNotEmpty && !exact)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
                    leading: Icon(CupertinoIcons.plus_circle_fill, color: c.accent),
                    title: Text(
                      'Create "#${_query.text.trim().replaceAll(RegExp(r'^#+'), '')}"',
                      style: AppType.body.copyWith(color: c.accent),
                    ),
                    onTap: _create,
                  ),
                for (final t in tags)
                  Semantics(
                    selected: _selected.contains(t.id),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
                      leading: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(color: tagColor(context, t), shape: BoxShape.circle),
                      ),
                      title: Text(t.name, style: AppType.body.copyWith(color: c.ink)),
                      subtitle: Text(
                        '${store.tagUsage(t)} notes',
                        style: AppType.footnote.copyWith(color: c.inkTertiary),
                      ),
                      trailing: _selected.contains(t.id) ? Icon(CupertinoIcons.checkmark_alt, color: c.accent) : null,
                      onTap: () => _toggle(t),
                    ),
                  ),
                if (store.tags.isEmpty && q.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(AppSpace.page),
                    child: Text(
                      'No tags yet. Type a name above to create one.',
                      style: AppType.subhead.copyWith(color: c.inkSecondary),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
