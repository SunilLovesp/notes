import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/items.dart';

/// A folder as a list row: icon, name, contents summary, favorite star and an optional
/// disclosure chevron for showing sub-folders in place.
class FolderRow extends StatelessWidget {
  const FolderRow({
    super.key,
    required this.folder,
    required this.onTap,
    this.depth = 0,
    this.expanded,
    this.onToggleExpanded,
    this.subtitle,
  });

  final Collection folder;
  final VoidCallback onTap;
  final int depth;

  /// Null when the row has no sub-folders to show.
  final bool? expanded;
  final VoidCallback? onToggleExpanded;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final notes = store.notesIn(folder.id).length;
    final tasks = store.tasksIn(folder.id).length;
    final subs = store.childrenOf(folder.id).length;
    String plural(int n, String w) => '$n $w${n == 1 ? '' : 's'}';
    final summary =
        subtitle ??
        [if (subs > 0) plural(subs, 'folder'), plural(notes, 'note'), if (tasks > 0) plural(tasks, 'task')].join(' · ');
    final tint = collectionColor(context, folder.colorIndex);

    final chevron = SizedBox(
      width: 32,
      height: 44,
      child: expanded == null
          ? null
          : Semantics(
              button: true,
              label: expanded! ? 'Hide sub-folders of ${folder.name}' : 'Show sub-folders of ${folder.name}',
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onToggleExpanded,
                child: AnimatedRotation(
                  turns: expanded! ? 0.25 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Icon(CupertinoIcons.chevron_right, size: 14, color: c.inkTertiary),
                ),
              ),
            ),
    );

    // The chevron sits outside the row's tap target so VoiceOver exposes it as its own button.
    return Padding(
      padding: EdgeInsets.only(left: AppSpace.page - 12 + depth * 20.0, right: AppSpace.page, top: 6, bottom: 6),
      child: Row(
        children: [
          chevron,
          Expanded(
            child: Pressable(
              onTap: onTap,
              scale: 0.985,
              semanticLabel: [
                folder.name,
                if (folder.favorite) 'favorite',
                summary,
                if (expanded != null) expanded! ? 'expanded' : 'collapsed',
              ].join(', '),
              child: Row(
                children: [
                  ItemGlyph(emoji: folder.emoji, size: 36, tint: tint),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                folder.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.headline.copyWith(color: c.ink),
                              ),
                            ),
                            if (folder.favorite) ...[
                              const SizedBox(width: 6),
                              Icon(CupertinoIcons.star_fill, size: 12, color: c.sand),
                            ],
                          ],
                        ),
                        const SizedBox(height: 1),
                        Text(
                          summary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.footnote.copyWith(color: c.inkSecondary),
                        ),
                      ],
                    ),
                  ),
                  Icon(CupertinoIcons.chevron_forward, size: 15, color: c.inkTertiary),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
