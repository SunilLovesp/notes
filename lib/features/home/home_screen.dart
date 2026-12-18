import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../navigation.dart';
import '../../state/settings_store.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/items.dart';
import '../shell/app_shell.dart';
import '../notes/note_actions.dart';
import '../templates/templates_screen.dart';
import '../settings/data_pages.dart';
import '../settings/settings_widgets.dart';
import 'customize_dashboard_sheet.dart';
import 'plus_widgets.dart';
import '../../premium/plus.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>();
    final c = context.colors;
    final isPlus = context.watch<PlusStore>().isPlus;
    final sections = settings.visibleSections.where((s) => isPlus || !s.premium);

    return Scaffold(
      backgroundColor: c.background,
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        slivers: [
          const SliverToBoxAdapter(child: _Header()),
          for (final s in sections)
            SliverToBoxAdapter(
              key: ValueKey(s),
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.section),
                child: _DashboardSectionView(section: s),
              ),
            ),
          SliverToBoxAdapter(
            child: Center(
              child: CupertinoButton(
                onPressed: () => showCustomizeDashboard(context),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(CupertinoIcons.slider_horizontal_3, size: 17, color: c.inkSecondary),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Customize dashboard',
                        overflow: TextOverflow.ellipsis,
                        style: AppType.subhead.copyWith(color: c.inkSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 130)),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final settings = context.watch<SettingsStore>();
    final store = context.watch<WorkspaceStore>();
    final name = settings.firstName;
    final openToday = store.todayTasks.where((t) => !t.done).length;
    final summary = openToday == 0
        ? 'Nothing due today. Enjoy the calm.'
        : '$openToday ${openToday == 1 ? 'task' : 'tasks'} for today';

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 8, AppSpace.page - 6, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    label: 'Workspace ${settings.workspaceName}',
                    excludeSemantics: true,
                    child: Row(
                      children: [
                        Text(settings.workspaceEmoji, style: const TextStyle(fontSize: 16)),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            settings.workspaceName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.subhead.copyWith(color: c.inkSecondary, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (settings.iCloudSync)
                  Semantics(
                    label: 'iCloud sync status',
                    button: true,
                    child: CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(44, 44),
                      onPressed: () =>
                          Navigator.of(context).push(CupertinoPageRoute(builder: (_) => const ICloudPage())),
                      child: const SyncStatusIcon(size: 22),
                    ),
                  ),
                Semantics(
                  label: 'Customize dashboard',
                  button: true,
                  excludeSemantics: true,
                  child: CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 44),
                    onPressed: () => showCustomizeDashboard(context),
                    child: Icon(CupertinoIcons.slider_horizontal_3, color: c.inkSecondary, size: 22),
                  ),
                ),
                _Avatar(
                  name: settings.displayName,
                  onTap: () => context.read<CupertinoTabController>().index = AppTab.settings.index,
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(Fmt.longToday().toUpperCase(), style: AppType.overline.copyWith(color: c.inkTertiary)),
            const SizedBox(height: 4),
            Semantics(
              header: true,
              child: Text(
                name.isEmpty ? Fmt.greeting() : '${Fmt.greeting()},\n$name',
                style: AppType.largeTitle.copyWith(color: c.ink),
              ),
            ),
            const SizedBox(height: 6),
            Text(summary, style: AppType.callout.copyWith(color: c.inkSecondary)),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Pressable(
                onTap: () => openSearch(context),
                scale: 0.98,
                semanticLabel: 'Search',
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(AppRadius.tile)),
                  child: Row(
                    children: [
                      Icon(CupertinoIcons.search, size: 18, color: c.inkTertiary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Search everything',
                          style: AppType.body.copyWith(color: c.inkTertiary, height: 1.2),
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

class _Avatar extends StatelessWidget {
  const _Avatar({required this.name, required this.onTap});

  final String? name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final initials = (name ?? '')
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();
    return Pressable(
      onTap: onTap,
      semanticLabel: 'Account and settings',
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: CircleAvatar(
          radius: 16,
          backgroundColor: c.accentSoft,
          child: initials.isEmpty
              ? Icon(CupertinoIcons.person_fill, size: 16, color: c.accent)
              : Text(
                  initials,
                  textScaler: TextScaler.noScaling,
                  style: AppType.footnote.copyWith(color: c.accent, fontWeight: FontWeight.w600),
                ),
        ),
      ),
    );
  }
}

/// Renders one dashboard section. Long-pressing a section title opens the customize sheet.
class _DashboardSectionView extends StatelessWidget {
  const _DashboardSectionView({required this.section});

  final DashboardSection section;

  void _goTo(BuildContext context, AppTab tab) {
    Haptics.selection();
    context.read<CupertinoTabController>().index = tab.index;
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<WorkspaceStore>();
    final c = context.colors;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.8);

    Widget header({String? action, VoidCallback? onAction, Widget? trailing}) => GestureDetector(
      onLongPress: () {
        Haptics.medium();
        showCustomizeDashboard(context);
      },
      child: SectionHeader(section.title, actionLabel: action, onAction: onAction, trailing: trailing),
    );

    Widget card(List<Widget> rows) {
      final children = <Widget>[];
      for (var i = 0; i < rows.length; i++) {
        children.add(rows[i]);
        if (i < rows.length - 1) {
          children.add(
            Padding(
              padding: const EdgeInsets.only(left: 56),
              child: Divider(color: c.separator),
            ),
          );
        }
      }
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
        child: AppCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: children),
        ),
      );
    }

    Widget carousel({required int count, required double height, required IndexedWidgetBuilder builder}) => SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
        itemCount: count,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: builder,
      ),
    );

    switch (section) {
      case DashboardSection.quickCreate:
        final items = [
          (CupertinoIcons.doc_text, 'Note', c.accent, () => createAndOpenNote(context)),
          (CupertinoIcons.checkmark_circle, 'Task', c.blue, () => createTask(context)),
          (CupertinoIcons.square_on_square, 'Template', c.sand, () => openTemplates(context)),
          (CupertinoIcons.folder_badge_plus, 'Collection', c.inkSecondary, () => createCollection(context)),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header(),
            carousel(
              count: items.length,
              height: 48 * scale,
              builder: (_, i) {
                final (icon, label, tint, onTap) = items[i];
                return Pressable(
                  onTap: onTap,
                  semanticLabel: 'New ${label.toLowerCase()}',
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: c.card,
                      borderRadius: BorderRadius.circular(AppRadius.tile),
                      border: Border.all(color: c.cardBorder, width: 0.75),
                    ),
                    child: Row(
                      children: [
                        Icon(icon, size: 18, color: tint),
                        const SizedBox(width: 8),
                        Text(
                          label,
                          style: AppType.subhead.copyWith(color: c.ink, fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        );

      case DashboardSection.todayTasks:
        final tasks = store.todayTasks;
        final done = tasks.where((t) => t.done).length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header(
              action: 'See all',
              onAction: () => _goTo(context, AppTab.tasks),
              trailing: tasks.isEmpty
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: _ProgressRing(value: done / tasks.length, label: '$done of ${tasks.length} done'),
                    ),
            ),
            if (tasks.isEmpty)
              EmptyHint(
                icon: CupertinoIcons.sun_max,
                message: 'No tasks due today.',
                actionLabel: 'Add',
                onAction: () {
                  final now = DateTime.now();
                  createTask(context, due: DateTime(now.year, now.month, now.day));
                },
              )
            else
              card([for (final t in tasks.take(5)) TaskRow(task: t, dense: true)]),
          ],
        );

      case DashboardSection.pinned:
      case DashboardSection.favorites:
        final pinned = section == DashboardSection.pinned;
        final notes = pinned ? store.pinnedNotes : store.favoriteNotes;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header(),
            if (notes.isEmpty)
              EmptyHint(
                icon: pinned ? CupertinoIcons.pin : CupertinoIcons.star,
                message: pinned
                    ? 'Pin notes you use often to keep them here.'
                    : 'Star notes to collect your favorites here.',
              )
            else
              carousel(
                count: notes.length,
                height: 160 * scale,
                builder: (_, i) => NoteCard(note: notes[i], width: 168 * (scale > 1.3 ? 1.3 : scale)),
              ),
          ],
        );

      case DashboardSection.recent:
        final notes = store.notesByRecent.take(4).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header(action: 'See all', onAction: () => _goTo(context, AppTab.notes)),
            if (notes.isEmpty)
              EmptyHint(
                icon: CupertinoIcons.doc_text,
                message: 'Your recently edited notes will appear here.',
                actionLabel: 'Write',
                onAction: () => createAndOpenNote(context),
              )
            else
              card([for (final n in notes) _CompactNoteRow(note: n)]),
          ],
        );

      case DashboardSection.reminders:
        final tasks = store.upcomingReminders.take(4).toList();
        final reminderNotes = store.notesWithReminders.take(3).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header(),
            if (tasks.isEmpty && reminderNotes.isEmpty)
              const EmptyHint(icon: CupertinoIcons.bell, message: 'No upcoming reminders.')
            else
              card([
                for (final t in tasks) TaskRow(task: t, showReminder: true, dense: true),
                for (final n in reminderNotes) _CompactNoteRow(note: n, trailing: Fmt.dayAndTime(n.reminder!)),
              ]),
          ],
        );

      case DashboardSection.collections:
        // Favorites first, then the rest of the top level.
        final favs = store.favoriteCollections;
        final cols = [...favs, ...store.rootCollections.where((x) => !favs.contains(x))];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header(action: 'See all', onAction: () => _goTo(context, AppTab.collections)),
            if (cols.isEmpty)
              EmptyHint(
                icon: CupertinoIcons.folder,
                message: 'Group notes and tasks into collections.',
                actionLabel: 'Create',
                onAction: () => createCollection(context),
              )
            else
              carousel(
                count: cols.length,
                height: 120 * scale,
                builder: (_, i) => CollectionTile(collection: cols[i], width: 150),
              ),
          ],
        );

      case DashboardSection.templates:
        final templates = store.templates;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header(action: 'All', onAction: () => openTemplates(context)),
            carousel(
              count: templates.length,
              height: 104 * scale,
              builder: (_, i) {
                final t = templates[i];
                return Pressable(
                  onTap: () => useTemplate(context, t),
                  semanticLabel: 'New from template ${t.name}',
                  child: SizedBox(
                    width: 140,
                    child: AppCard(
                      color: Color.alphaBlend(c.accent.withValues(alpha: 0.06), c.card),
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.emoji, style: const TextStyle(fontSize: 22)),
                          const Spacer(),
                          Text(
                            t.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.subhead.copyWith(color: c.ink, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        );

      case DashboardSection.writingStats:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header(),
            WritingStatsCard(store: store),
          ],
        );
      case DashboardSection.weekAgenda:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header(action: 'Tasks', onAction: () => _goTo(context, AppTab.tasks)),
            WeekAgendaCard(store: store),
          ],
        );
      case DashboardSection.rediscover:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header(),
            RediscoverCard(store: store),
          ],
        );

      case DashboardSection.activity:
        final items = store.visibleActivity.take(6).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header(),
            if (items.isEmpty)
              const EmptyHint(icon: CupertinoIcons.clock, message: 'Your activity will show up here.')
            else
              card([for (final a in items) _ActivityRow(activity: a)]),
          ],
        );
    }
  }
}

/// Smaller note row used inside dashboard cards.
class _CompactNoteRow extends StatelessWidget {
  const _CompactNoteRow({required this.note, this.trailing});

  final Note note;

  /// Replaces the "edited …" label (e.g. a reminder time).
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      scale: 0.985,
      onTap: () => openNote(context, note),
      onLongPress: () => showNoteActions(context, note),
      semanticLabel: '${note.displayTitle}, edited ${Fmt.ago(note.updatedAt)}',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            ItemGlyph(emoji: note.emoji, size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                note.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.body.copyWith(color: c.ink, height: 1.2),
              ),
            ),
            const SizedBox(width: 8),
            Text(trailing ?? Fmt.ago(note.updatedAt), style: AppType.footnote.copyWith(color: c.inkTertiary)),
          ],
        ),
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.activity});

  final Activity activity;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.read<WorkspaceStore>();
    final (icon, verb, tint) = switch (activity.kind) {
      ActivityKind.noteCreated => (CupertinoIcons.doc_text, 'Created', c.accent),
      ActivityKind.noteEdited => (CupertinoIcons.pencil, 'Edited', c.blue),
      ActivityKind.taskCreated => (CupertinoIcons.plus_circle, 'Added task', c.blue),
      ActivityKind.taskCompleted => (CupertinoIcons.checkmark_circle, 'Completed', c.accent),
      ActivityKind.collectionCreated => (CupertinoIcons.folder, 'New collection', c.sand),
    };
    final note = store.note(activity.refId);
    final task = store.task(activity.refId);
    final col = store.collection(activity.refId);
    // Prefer the live title so renamed items read correctly.
    final label = note?.displayTitle ?? task?.title ?? col?.name ?? activity.label;

    return Pressable(
      scale: 0.985,
      semanticLabel: '$verb $label, ${Fmt.ago(activity.at)}',
      onTap: note != null
          ? () => openNote(context, note)
          : task != null
          ? () => openTask(context, task)
          : col != null
          ? () => openCollection(context, col)
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            ItemGlyph(icon: icon, tint: tint, size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$verb ',
                      style: TextStyle(color: c.inkSecondary),
                    ),
                    TextSpan(
                      text: label,
                      style: TextStyle(color: c.ink, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppType.subhead,
              ),
            ),
            const SizedBox(width: 8),
            Text(Fmt.ago(activity.at), style: AppType.footnote.copyWith(color: c.inkTertiary)),
          ],
        ),
      ),
    );
  }
}

class _ProgressRing extends StatelessWidget {
  const _ProgressRing({required this.value, required this.label});

  final double value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: value),
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeOutCubic,
              builder: (_, v, _) => CircularProgressIndicator(
                value: v,
                strokeWidth: 2.5,
                backgroundColor: c.fill,
                color: c.accent,
                strokeCap: StrokeCap.round,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.footnote.copyWith(color: c.inkSecondary),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}
