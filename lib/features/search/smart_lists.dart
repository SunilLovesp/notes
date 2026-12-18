import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../navigation.dart';
import '../../premium/paywall.dart';
import '../../premium/plus.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../notes/note_actions.dart';
import 'search_engine.dart';

SearchOptions optionsOf(SavedSearch s) => SearchOptions(
  types: {for (final t in s.types) ?SearchType.values.asNameMap()[t]},
  date: DateRange.values.asNameMap()[s.date] ?? DateRange.any,
  pinned: s.pinned,
  favorite: s.favorite,
);

/// Opens search pre-filled with a smart list.
Future<void> openSmartList(BuildContext context, SavedSearch s) =>
    openSearch(context, query: s.query, options: optionsOf(s));

/// Saves the current search as a smart list (Notes Plus). Opening existing smart lists is
/// always free.
Future<void> saveSmartList(BuildContext context, String query, SearchOptions options) async {
  if (!await requirePlus(context, PlusFeature.smartLists) || !context.mounted) return;
  final name = await promptText(
    context,
    title: 'Save as Smart List',
    message: 'It stays up to date as your notes and tasks change.',
    initial: query.trim(),
    placeholder: 'Name',
    action: 'Save',
  );
  if (name == null || !context.mounted) return;
  context.read<WorkspaceStore>().addSavedSearch(
    SavedSearch(
      name: name,
      query: query.trim(),
      types: [for (final t in options.types) t.name],
      date: options.date.name,
      pinned: options.pinned,
      favorite: options.favorite,
    ),
  );
  Haptics.medium();
  showAppSnackBar(context, 'Saved to Smart Lists in Collections');
}

Future<void> showSmartListActions(BuildContext context, SavedSearch s) async {
  final store = context.read<WorkspaceStore>();
  final choice = await showCupertinoModalPopup<String>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: Text(s.name),
      message: Text(describeSmartList(s)),
      actions: [
        CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, 'rename'), child: const Text('Rename')),
        CupertinoActionSheetAction(
          isDestructiveAction: true,
          onPressed: () => Navigator.pop(ctx, 'delete'),
          child: const Text('Delete Smart List'),
        ),
      ],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
    ),
  );
  if (!context.mounted) return;
  if (choice == 'rename') {
    final name = await promptText(context, title: 'Rename Smart List', initial: s.name, action: 'Rename');
    if (name != null) store.renameSavedSearch(s, name);
  } else if (choice == 'delete') {
    Haptics.heavy();
    final undo = store.deleteSavedSearch(s);
    showUndoToast(context, 'Smart list deleted', undo);
  }
}

/// Human-readable summary, e.g. `tag:work · Tasks · Past 7 days`.
String describeSmartList(SavedSearch s) {
  final o = optionsOf(s);
  return [
    if (s.query.isNotEmpty) s.query,
    for (final t in o.types) t.label,
    if (o.date != DateRange.any) o.date.label,
    if (o.pinned) 'Pinned',
    if (o.favorite) 'Favorites',
  ].join(' · ');
}

/// A list row for a smart list.
class SmartListRow extends StatelessWidget {
  const SmartListRow({super.key, required this.search, this.onOpen});
  final SavedSearch search;

  /// Defaults to opening search with the smart list.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      label: 'Smart list ${search.name}. ${describeSmartList(search)}',
      excludeSemantics: true,
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Smart list options'): () => showSmartListActions(context, search),
      },
      child: InkWell(
        onTap: onOpen ?? () => openSmartList(context, search),
        onLongPress: () {
          Haptics.medium();
          showSmartListActions(context, search);
        },
        highlightColor: c.fill,
        splashColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.page, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(9)),
                child: Icon(CupertinoIcons.sparkles, size: 17, color: c.accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      search.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.body.copyWith(color: c.ink),
                    ),
                    Text(
                      describeSmartList(search),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.footnote.copyWith(color: c.inkTertiary),
                    ),
                  ],
                ),
              ),
              Icon(CupertinoIcons.chevron_right, size: 15, color: c.inkTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

/// A one-field text prompt. Returns null if cancelled.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  String? message,
  String initial = '',
  String placeholder = '',
  String action = 'OK',
}) async {
  final controller = TextEditingController(text: initial);
  final result = await showCupertinoDialog<String>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (message != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(message)),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: CupertinoTextField(
              controller: controller,
              autofocus: true,
              placeholder: placeholder,
              textCapitalization: TextCapitalization.sentences,
              onSubmitted: (v) => Navigator.pop(ctx, v),
            ),
          ),
        ],
      ),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx, controller.text),
          child: Text(action),
        ),
      ],
    ),
  );
  controller.dispose();
  final t = result?.trim();
  return t == null || t.isEmpty ? null : t;
}
