import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../navigation.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// The quick-create action, available from every tab via the floating + button.
class QuickCreateSheet extends StatefulWidget {
  const QuickCreateSheet({super.key});

  @override
  State<QuickCreateSheet> createState() => _QuickCreateSheetState();
}

class _QuickCreateSheetState extends State<QuickCreateSheet> {
  final _capture = TextEditingController();
  String? _lastAdded;

  @override
  void dispose() {
    _capture.dispose();
    super.dispose();
  }

  /// Runs [action] against the context that opened the sheet, after closing it.
  void _then(void Function(BuildContext ctx) action) {
    final nav = Navigator.of(context);
    nav.pop();
    action(nav.context);
  }

  void _captureTask() {
    final text = _capture.text.trim();
    if (text.isEmpty) return;
    final now = DateTime.now();
    context.read<WorkspaceStore>().createTask(title: text, due: DateTime(now.year, now.month, now.day));
    Haptics.medium();
    _capture.clear();
    setState(() => _lastAdded = text);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final actions = [
      (CupertinoIcons.doc_text, 'Note', c.accent, () => _then((ctx) => createAndOpenNote(ctx))),
      (CupertinoIcons.checkmark_circle, 'Task', c.blue, () => _then((ctx) => createTask(ctx))),
      (CupertinoIcons.square_on_square, 'Template', c.sand, () => _then((ctx) => openTemplates(ctx))),
      (CupertinoIcons.folder, 'Collection', c.inkSecondary, () => _then((ctx) => createCollection(ctx))),
    ];

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Create', style: AppType.title2.copyWith(color: c.ink)),
            const SizedBox(height: 16),
            Row(
              children: [
                for (final (i, a) in actions.indexed) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(
                    child: Pressable(
                      semanticLabel: 'New ${a.$2.toLowerCase()}',
                      onTap: a.$4,
                      child: AppCard(
                        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
                        child: Column(
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: a.$3.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(a.$1, color: a.$3, size: 22),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              a.$2,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.footnote.copyWith(color: c.ink, fontWeight: FontWeight.w500),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 18),
            AppCard(
              padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
              child: Row(
                children: [
                  Icon(CupertinoIcons.bolt, size: 18, color: c.inkTertiary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _capture,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.done,
                      style: AppType.body.copyWith(color: c.ink),
                      decoration: const InputDecoration(hintText: 'Quick task for today…'),
                      onSubmitted: (_) => _captureTask(),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 150),
                    opacity: _capture.text.trim().isEmpty ? 0.3 : 1,
                    child: Semantics(
                      label: 'Add quick task',
                      button: true,
                      excludeSemantics: true,
                      child: CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(44, 44),
                        onPressed: _captureTask,
                        child: Icon(CupertinoIcons.arrow_up_circle_fill, size: 30, color: c.accent),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: _lastAdded == null
                  ? const SizedBox(width: double.infinity)
                  : Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10, left: 4),
                        child: Row(
                          children: [
                            Icon(CupertinoIcons.checkmark_alt, size: 16, color: c.accent),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Added "$_lastAdded" to Today',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.footnote.copyWith(color: c.inkSecondary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
