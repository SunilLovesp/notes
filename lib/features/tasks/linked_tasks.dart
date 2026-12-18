import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../navigation.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/items.dart';

/// Tasks linked to a note, with a shortcut to add another.
Future<void> showLinkedTasks(BuildContext context, Note note) => showAppSheet(
  context,
  builder: (ctx) {
    final c = ctx.colors;
    final store = ctx.watch<WorkspaceStore>();
    final tasks = store.tasksLinkedTo(note.id);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Linked tasks', style: AppType.title2.copyWith(color: c.ink)),
                  ),
                  CupertinoButton(
                    onPressed: () => createTask(ctx, linkNoteId: note.id),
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
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 16),
                children: [
                  if (tasks.isEmpty)
                    const EmptyHint(icon: CupertinoIcons.checkmark_square, message: 'No tasks linked to this note.')
                  else
                    for (final t in tasks) TaskRow(task: t),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  },
);
