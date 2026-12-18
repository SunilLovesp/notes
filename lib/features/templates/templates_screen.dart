import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../editor/block_widgets.dart';
import '../../editor/document_controller.dart';
import '../../models/models.dart';
import '../../navigation.dart';
import '../../premium/paywall.dart';
import '../../premium/plus.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/emoji_picker.dart';
import '../notes/note_actions.dart';

/// Opens a new note pre-filled from [t].
/// Advanced (Plus) templates ask for Plus first; everything else is free.
Future<void> useTemplate(BuildContext context, NoteTemplate t, {String? collectionId}) async {
  if (t.premium && !await requirePlus(context, PlusFeature.templates)) return;
  if (!context.mounted) return;
  Haptics.medium();
  final note = context.read<WorkspaceStore>().createFromTemplate(t, collectionId: collectionId);
  return openNote(context, note, isNew: false);
}

/// The template gallery: built-in templates, the user's own, search and previews.
class TemplateGallery extends StatefulWidget {
  const TemplateGallery({super.key, this.collectionId});

  final String? collectionId;

  @override
  State<TemplateGallery> createState() => _TemplateGalleryState();
}

class _TemplateGalleryState extends State<TemplateGallery> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.watch<WorkspaceStore>();
    final q = _query.trim().toLowerCase();
    bool match(NoteTemplate t) => q.isEmpty || '${t.name} ${t.description} ${t.category}'.toLowerCase().contains(q);
    final builtIn = store.templates.where((t) => t.builtIn && match(t)).toList();
    final mine = store.customTemplates.where(match).toList();

    Widget grid(List<NoteTemplate> items) => SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 220,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          mainAxisExtent: 150 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6),
        ),
        delegate: SliverChildBuilderDelegate(
          (context, i) => _TemplateCard(template: items[i], collectionId: widget.collectionId),
          childCount: items.length,
        ),
      ),
    );

    return Scaffold(
      backgroundColor: c.background,
      body: CustomScrollView(
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: const Text('Templates'),
            previousPageTitle: 'Back',
            backgroundColor: c.background.withValues(alpha: 0.9),
            border: Border(bottom: BorderSide(color: c.separator, width: 0.5)),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.page, 8, AppSpace.page, 4),
              child: CupertinoSearchTextField(
                placeholder: 'Search templates',
                backgroundColor: c.fill,
                style: AppType.body.copyWith(color: c.ink),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
          ),
          if (mine.isNotEmpty) ...[
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
            const SliverToBoxAdapter(child: SectionHeader('My templates')),
            grid(mine),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
          const SliverToBoxAdapter(child: SectionHeader('Gallery')),
          grid(builtIn),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.page, 20, AppSpace.page, 60),
              child: Text(
                'Save any note as a template from its ⋯ menu. Long-press your templates to edit them.',
                style: AppType.footnote.copyWith(color: c.inkTertiary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard({required this.template, this.collectionId});

  final NoteTemplate template;
  final String? collectionId;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = template;
    return Pressable(
      semanticLabel: '${t.name}. ${t.description}',
      onTap: () => showTemplatePreview(context, t, collectionId: collectionId),
      onLongPress: t.builtIn ? null : () => _customActions(context, t),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(11)),
                  child: Text(t.emoji, style: const TextStyle(fontSize: 22), textScaler: TextScaler.noScaling),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    t.builtIn ? t.category.toUpperCase() : 'MINE',
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.overline.copyWith(color: c.inkTertiary, fontSize: 10),
                  ),
                ),
                if (t.premium) ...[const SizedBox(width: 6), const PlusBadge()],
              ],
            ),
            const SizedBox(height: 10),
            Text(
              t.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.headline.copyWith(color: c.ink),
            ),
            const SizedBox(height: 2),
            Expanded(
              child: Text(
                t.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppType.footnote.copyWith(color: c.inkSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _customActions(BuildContext context, NoteTemplate t) async {
  final store = context.read<WorkspaceStore>();
  final choice = await showCupertinoModalPopup<String>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: Text(t.name),
      actions: [
        CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx, 'edit'),
          child: const Text('Edit name and icon'),
        ),
        CupertinoActionSheetAction(
          isDestructiveAction: true,
          onPressed: () => Navigator.pop(ctx, 'delete'),
          child: const Text('Delete'),
        ),
      ],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
    ),
  );
  if (!context.mounted) return;
  if (choice == 'edit') {
    await showTemplateDetailsSheet(context, existing: t);
  } else if (choice == 'delete') {
    Haptics.heavy();
    final undo = store.deleteTemplate(t);
    showUndoToast(context, 'Template deleted', undo);
  }
}

/// Shows a read-only rendering of a template with "Use template".
Future<void> showTemplatePreview(BuildContext context, NoteTemplate t, {String? collectionId}) => showAppSheet(
  context,
  expand: true,
  builder: (_) => _TemplatePreview(template: t, collectionId: collectionId),
);

class _TemplatePreview extends StatefulWidget {
  const _TemplatePreview({required this.template, this.collectionId});
  final NoteTemplate template;
  final String? collectionId;

  @override
  State<_TemplatePreview> createState() => _TemplatePreviewState();
}

class _TemplatePreviewState extends State<_TemplatePreview> {
  // A throwaway document of copies, so previewing never touches the template.
  late final _doc = DocumentController([
    for (final b in widget.template.blocks) b.copy(newIdentity: true),
  ], onChanged: () {});

  @override
  void dispose() {
    _doc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = widget.template;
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
                      Text(t.emoji, style: const TextStyle(fontSize: 40)),
                      const SizedBox(height: 6),
                      Text(t.name, style: AppType.title1.copyWith(color: c.ink)),
                      if (t.description.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(t.description, style: AppType.subhead.copyWith(color: c.inkSecondary)),
                      ],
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
            child: PrimaryButton(
              label: 'Use template',
              icon: CupertinoIcons.doc_on_doc,
              onPressed: () {
                final nav = Navigator.of(context)..pop();
                useTemplate(nav.context, t, collectionId: widget.collectionId);
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Saves [note] as a custom template, or edits an existing custom template.
/// Saving new templates is part of Notes Plus; editing ones you already have is always free.
Future<void> showTemplateDetailsSheet(BuildContext context, {Note? note, NoteTemplate? existing}) async {
  if (existing == null && !await requirePlus(context, PlusFeature.templates)) return;
  if (!context.mounted) return;
  await showAppSheet(
    context,
    builder: (_) => _TemplateDetails(note: note, existing: existing),
  );
}

class _TemplateDetails extends StatefulWidget {
  const _TemplateDetails({this.note, this.existing});
  final Note? note;
  final NoteTemplate? existing;

  @override
  State<_TemplateDetails> createState() => _TemplateDetailsState();
}

class _TemplateDetailsState extends State<_TemplateDetails> {
  late final _name = TextEditingController(text: widget.existing?.name ?? widget.note?.title);
  late final _description = TextEditingController(text: widget.existing?.description);
  late String _emoji = widget.existing?.emoji ?? widget.note?.emoji ?? '📄';

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  void _save() {
    final store = context.read<WorkspaceStore>();
    if (widget.existing != null) {
      store.updateTemplate(widget.existing!, name: _name.text, emoji: _emoji, description: _description.text);
      Navigator.pop(context);
    } else {
      store.saveAsTemplate(widget.note!, name: _name.text, emoji: _emoji, description: _description.text);
      final nav = Navigator.of(context)..pop();
      showAppSnackBar(nav.context, 'Saved to My templates');
    }
    Haptics.medium();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.existing == null ? 'Save as template' : 'Edit template',
              style: AppType.title3.copyWith(color: c.ink),
            ),
            const SizedBox(height: 16),
            AppCard(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Row(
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
                          decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(12)),
                          child: Text(_emoji, style: const TextStyle(fontSize: 22)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _name,
                          autofocus: true,
                          textCapitalization: TextCapitalization.words,
                          style: AppType.headline.copyWith(color: c.ink, fontSize: 18),
                          decoration: const InputDecoration(hintText: 'Template name', isCollapsed: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _description,
                    maxLines: null,
                    style: AppType.subhead.copyWith(color: c.inkSecondary),
                    decoration: InputDecoration(
                      hintText: 'Short description (optional)',
                      hintStyle: AppType.subhead.copyWith(color: c.inkTertiary),
                      isCollapsed: true,
                    ),
                  ),
                ],
              ),
            ),
            if (widget.note != null)
              Padding(
                padding: const EdgeInsets.only(top: 10, left: 4),
                child: Text(
                  'Includes the note\'s ${widget.note!.blocks.length} blocks. Tip: use {{date}} in the note title '
                  'to insert today\'s date in new notes.',
                  style: AppType.footnote.copyWith(color: c.inkTertiary),
                ),
              ),
            const SizedBox(height: 20),
            PrimaryButton(label: 'Save', onPressed: _name.text.trim().isEmpty ? null : _save),
          ],
        ),
      ),
    );
  }
}
