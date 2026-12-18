import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../navigation.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/items.dart';

/// Opens a new note pre-filled from [t].
Future<void> useTemplate(BuildContext context, NoteTemplate t, {String? collectionId}) {
  Haptics.medium();
  final note = context.read<WorkspaceStore>().createFromTemplate(t, collectionId: collectionId);
  return openNote(context, note, isNew: false);
}

class TemplatesSheet extends StatelessWidget {
  const TemplatesSheet({super.key, this.collectionId});

  final String? collectionId;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final templates = context.read<WorkspaceStore>().templates;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 4),
          child: Text('Templates', style: AppType.title2.copyWith(color: c.ink)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 12),
          child: Text(
            'Start a note with structure already in place.',
            style: AppType.subhead.copyWith(color: c.inkSecondary),
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 4, AppSpace.page, 32),
            itemCount: templates.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, i) {
              final t = templates[i];
              return Pressable(
                semanticLabel: '${t.name}. ${t.description}',
                onTap: () {
                  final nav = Navigator.of(context);
                  nav.pop();
                  useTemplate(nav.context, t, collectionId: collectionId);
                },
                child: AppCard(
                  child: Row(
                    children: [
                      ItemGlyph(emoji: t.emoji, size: 42),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t.name, style: AppType.headline.copyWith(color: c.ink)),
                            const SizedBox(height: 2),
                            Text(t.description, style: AppType.subhead.copyWith(color: c.inkSecondary)),
                          ],
                        ),
                      ),
                      Icon(CupertinoIcons.chevron_forward, size: 16, color: c.inkTertiary),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
