import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../editor/block_widgets.dart';
import '../../editor/document_controller.dart';
import '../../models/models.dart';
import '../../state/version_history.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/large_title_page.dart';

/// What the user chose to do with a version.
enum VersionAction { restore, restoreAsCopy }

/// Lists a note's saved versions, newest first. Choosing one shows it read-only with
/// "Restore" and "Restore as Copy"; the choice is returned to the caller (the editor).
class VersionHistoryScreen extends StatelessWidget {
  const VersionHistoryScreen({super.key, required this.note, required this.onAction});

  final Note note;
  final void Function(NoteVersion v, VersionAction action) onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final versions = context.watch<VersionHistory>().versionsOf(note.id);
    final current = VersionHistory.signatureOf(note.title, note.blocks);

    // Group by day.
    final groups = <String, List<NoteVersion>>{};
    for (final v in versions) {
      (groups[Fmt.relativeDay(v.at)] ??= []).add(v);
    }

    return LargeTitlePage(
      title: 'Version History',
      previousPageTitle: 'Note',
      bottomPadding: 40,
      slivers: [
        if (versions.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: CupertinoIcons.clock,
              title: 'No versions yet',
              message:
                  'Versions are saved automatically when you open and close a note, and every few minutes '
                  'while you write.',
            ),
          )
        else ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.page + 4, 4, AppSpace.page, 16),
              child: Text(
                'Saved automatically on this iPhone. Up to ${VersionHistory.maxPerNote} versions per note are kept '
                'for ${VersionHistory.keepFor.inDays} days.',
                style: AppType.footnote.copyWith(color: c.inkTertiary),
              ),
            ),
          ),
          for (final MapEntry(key: day, value: list) in groups.entries)
            SliverToBoxAdapter(
              child: GroupedSection(
                header: day,
                children: [
                  for (final v in list)
                    _VersionRow(
                      version: v,
                      isCurrent: v.signature == current,
                      onTap: () => _open(context, v, isCurrent: v.signature == current),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  Future<void> _open(BuildContext context, NoteVersion v, {required bool isCurrent}) async {
    final action = await showAppSheet<VersionAction>(
      context,
      expand: true,
      builder: (_) => _VersionPreview(version: v, isCurrent: isCurrent),
    );
    if (action == null || !context.mounted) return;
    Navigator.of(context).pop();
    onAction(v, action);
  }
}

class _VersionRow extends StatelessWidget {
  const _VersionRow({required this.version, required this.isCurrent, required this.onTap});

  final NoteVersion version;
  final bool isCurrent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final v = version;
    final words = v.wordCount;
    final subtitle = ['$words ${words == 1 ? 'word' : 'words'}', if (v.preview.isNotEmpty) v.preview].join(' · ');
    return Semantics(
      button: true,
      label: '${Fmt.time(v.at)}${isCurrent ? ', current' : ''}. ${v.displayTitle}. $subtitle',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        highlightColor: c.fill,
        splashColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(Fmt.time(v.at), style: AppType.headline.copyWith(color: c.ink)),
                        if (isCurrent) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(5)),
                            child: Text('Current', style: AppType.caption.copyWith(color: c.accent)),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      v.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.subhead.copyWith(color: c.inkSecondary),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.footnote.copyWith(color: c.inkTertiary),
                    ),
                  ],
                ),
              ),
              Icon(CupertinoIcons.chevron_right, size: 16, color: c.inkTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

class _VersionPreview extends StatefulWidget {
  const _VersionPreview({required this.version, required this.isCurrent});
  final NoteVersion version;
  final bool isCurrent;

  @override
  State<_VersionPreview> createState() => _VersionPreviewState();
}

class _VersionPreviewState extends State<_VersionPreview> {
  // Copies, so previewing never touches the saved version.
  late final _doc = DocumentController([
    for (final b in widget.version.blocks) b.copy(newIdentity: true),
  ], onChanged: () {});

  @override
  void dispose() {
    _doc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final v = widget.version;
    return Column(
      children: [
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(Fmt.dayAndTime(v.at).toUpperCase(), style: AppType.overline.copyWith(color: c.inkTertiary)),
                      const SizedBox(height: 6),
                      Text(v.displayTitle, style: AppType.title1.copyWith(color: c.ink)),
                      const SizedBox(height: 12),
                      Divider(color: c.separator),
                    ],
                  ),
                ),
              ),
              SliverIgnorePointer(sliver: BlockListSliver(doc: _doc, readOnly: true)),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 8, AppSpace.page, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!widget.isCurrent) ...[
                  PrimaryButton(
                    label: 'Restore This Version',
                    icon: CupertinoIcons.arrow_counterclockwise,
                    onPressed: () => Navigator.pop(context, VersionAction.restore),
                  ),
                  const SizedBox(height: 8),
                ],
                SecondaryButton(
                  label: 'Restore as Copy',
                  icon: CupertinoIcons.doc_on_doc,
                  onPressed: () => Navigator.pop(context, VersionAction.restoreAsCopy),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
