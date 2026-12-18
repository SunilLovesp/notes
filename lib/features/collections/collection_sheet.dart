import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/emoji_picker.dart';

/// Creates a collection (or a folder inside [parentId]), or edits [collection].
class CollectionSheet extends StatefulWidget {
  const CollectionSheet({super.key, this.collection, this.parentId});

  final Collection? collection;
  final String? parentId;

  @override
  State<CollectionSheet> createState() => _CollectionSheetState();
}

class _CollectionSheetState extends State<CollectionSheet> {
  late final _name = TextEditingController(text: widget.collection?.name);
  late String _emoji = widget.collection?.emoji ?? (widget.parentId != null ? '📁' : '🗂️');
  late int _color = widget.collection?.colorIndex ?? 0;

  bool get _editing => widget.collection != null;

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
    Collection result;
    if (_editing) {
      store.updateCollection(widget.collection!, name: name, emoji: _emoji, colorIndex: _color);
      result = widget.collection!;
    } else {
      result = store.createCollection(name: name, emoji: _emoji, colorIndex: _color, parentId: widget.parentId);
    }
    Haptics.medium();
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final title = _editing ? 'Edit' : (widget.parentId != null ? 'New folder' : 'New collection');
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: AppType.title3.copyWith(color: c.ink)),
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
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: collectionColor(context, _color).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(_emoji, style: const TextStyle(fontSize: 24)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _name,
                      autofocus: !_editing,
                      // The built-in Archive keeps its name.
                      readOnly: widget.collection?.isArchive ?? false,
                      textCapitalization: TextCapitalization.words,
                      style: AppType.headline.copyWith(color: c.ink, fontSize: 18),
                      decoration: const InputDecoration(hintText: 'Name', isCollapsed: true),
                      onSubmitted: (_) => _save(),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text('COLOR', style: AppType.overline.copyWith(color: c.inkTertiary)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              children: [
                for (var i = 0; i < collectionColorCount; i++)
                  Semantics(
                    selected: i == _color,
                    label: 'Color ${i + 1}',
                    button: true,
                    excludeSemantics: true,
                    child: GestureDetector(
                      onTap: () {
                        Haptics.selection();
                        setState(() => _color = i);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: collectionColor(context, i),
                          shape: BoxShape.circle,
                          border: Border.all(color: i == _color ? c.ink : Colors.transparent, width: 2.5),
                        ),
                        child: i == _color ? const Icon(CupertinoIcons.checkmark, size: 16, color: Colors.white) : null,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 28),
            PrimaryButton(label: _editing ? 'Save' : 'Create', onPressed: _name.text.trim().isEmpty ? null : _save),
          ],
        ),
      ),
    );
  }
}
