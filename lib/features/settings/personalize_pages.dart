import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../premium/paywall.dart';
import '../../premium/plus.dart';
import '../../state/settings_store.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/appearance_pickers.dart';
import '../../widgets/common.dart';
import 'settings_widgets.dart';

class AppearancePage extends StatelessWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context) => const SettingsPage(
    title: 'Appearance',
    children: [
      Padding(
        padding: EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 12),
        child: AppCard(child: ThemeModePicker()),
      ),
      Padding(
        padding: EdgeInsets.symmetric(horizontal: AppSpace.page + 4),
        child: _Footnote('System follows your iPhone\'s Light and Dark setting, including scheduled changes.'),
      ),
    ],
  );
}

class _Footnote extends StatelessWidget {
  const _Footnote(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(text, style: AppType.footnote.copyWith(color: context.colors.inkTertiary));
}

class ThemesPage extends StatelessWidget {
  const ThemesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.watch<SettingsStore>();
    final isPlus = context.watch<PlusStore>().isPlus;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SettingsPage(
      title: 'Themes',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page + 4, 0, AppSpace.page, 8),
          child: Text('ACCENT COLOR', style: AppType.overline.copyWith(color: c.inkTertiary)),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 24),
          child: AppCard(child: AccentPicker()),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page + 4, 0, AppSpace.page, 8),
          child: Text('TONE', style: AppType.overline.copyWith(color: c.inkTertiary)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
          child: GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.5,
            children: [
              for (final t in ThemeTone.values)
                Semantics(
                  selected: s.tone == t,
                  button: true,
                  label: '${t.label} tone',
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () async {
                      Haptics.selection();
                      if (t.plus && !await requirePlus(context, PlusFeature.themes)) return;
                      s.setCustomization(tone: t);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: dark ? t.darkBg : t.lightBg,
                        borderRadius: BorderRadius.circular(AppRadius.card),
                        border: Border.all(color: s.tone == t ? c.accent : c.cardBorder, width: s.tone == t ? 2 : 1),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                color: dark ? t.darkCard : t.lightCard,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: dark ? Palette.nightLine : t.lightLine),
                              ),
                              padding: const EdgeInsets.all(8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(height: 5, width: 40, color: c.accent),
                                  const SizedBox(height: 5),
                                  Container(
                                    height: 4,
                                    width: 60,
                                    color: (dark ? Palette.nightInk : Palette.charcoal).withValues(alpha: 0.3),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  t.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppType.subhead.copyWith(
                                    color: dark ? Palette.nightInk : Palette.charcoal,
                                    fontWeight: s.tone == t ? FontWeight.w700 : FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (t.plus && !isPlus) ...[const SizedBox(width: 6), const PlusBadge()],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class TypographyPage extends StatelessWidget {
  const TypographyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.watch<SettingsStore>();
    final isPlus = context.watch<PlusStore>().isPlus;
    final font = s.effectiveFont(isPlus);
    final body = AppType.body.copyWith(
      fontFamily: font.family,
      fontSize: 17 * s.editorSize.scale,
      height: s.lineSpacing.height,
      color: c.ink,
    );
    return SettingsPage(
      title: 'Typography',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 24),
          child: AppCard(
            child: Semantics(
              label: 'Preview',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'A calm place for your thoughts',
                    style: AppType.title3.copyWith(
                      fontFamily: font.family,
                      fontSize: 20 * s.editorSize.scale,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'This is how your notes will read. Text in the app follows your iPhone\'s text size; these settings '
                    'change how note content looks.',
                    style: body,
                  ),
                ],
              ),
            ),
          ),
        ),
        ChoiceSection<EditorFont>(
          header: 'Note font',
          options: EditorFont.values,
          selected: s.editorFont,
          label: (f) => f.label,
          trailing: (f) => f.plus && !isPlus ? const PlusBadge() : null,
          onSelect: (f) async {
            if (f.plus && !await requirePlus(context, PlusFeature.fonts)) return;
            s.setCustomization(font: f);
          },
        ),
        ChoiceSection<EditorSize>(
          header: 'Note text size',
          footer: 'Applied on top of your iPhone\'s text size (Dynamic Type).',
          options: EditorSize.values,
          selected: s.editorSize,
          label: (f) => f.label,
          onSelect: (f) => s.setCustomization(size: f),
        ),
        ChoiceSection<LineSpacing>(
          header: 'Line spacing',
          options: LineSpacing.values,
          selected: s.lineSpacing,
          label: (f) => f.label,
          onSelect: (f) => s.setCustomization(spacing: f),
        ),
      ],
    );
  }
}

class EditorPrefsPage extends StatelessWidget {
  const EditorPrefsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsStore>();
    return SettingsPage(
      title: 'Editor',
      children: [
        GroupedSection(
          header: 'Writing',
          footer:
              'Markdown shortcuts turn "# ", "- ", "[] " and "> " at the start of a line into headings, lists, '
              'checklists and quotes.',
          children: [
            SwitchRow(
              icon: CupertinoIcons.number,
              title: 'Markdown shortcuts',
              value: s.markdownShortcuts,
              onChanged: (v) => s.setCustomization(markdownShortcuts: v),
            ),
            SwitchRow(
              icon: CupertinoIcons.textformat_abc_dottedunderline,
              title: 'Spelling and autocorrect',
              value: s.spellCheck,
              onChanged: (v) => s.setCustomization(spellCheck: v),
            ),
            SwitchRow(
              icon: CupertinoIcons.textformat,
              title: 'Smart quotes and dashes',
              value: s.smartPunctuation,
              onChanged: (v) => s.setCustomization(smartPunctuation: v),
            ),
          ],
        ),
        GroupedSection(
          header: 'Display',
          children: [
            SwitchRow(
              icon: CupertinoIcons.number_square,
              title: 'Word count',
              value: s.showWordCount,
              onChanged: (v) => s.setCustomization(showWordCount: v),
            ),
            SwitchRow(
              icon: CupertinoIcons.waveform,
              title: 'Haptic feedback',
              value: s.haptics,
              onChanged: s.setHaptics,
            ),
          ],
        ),
      ],
    );
  }
}

class DefaultsPage extends StatelessWidget {
  const DefaultsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsStore>();
    final store = context.watch<WorkspaceStore>();
    return SettingsPage(
      title: 'Sorting & Layout',
      children: [
        ChoiceSection<NoteLayout>(
          header: 'Note layout',
          options: NoteLayout.values,
          selected: s.noteLayout,
          label: (l) => l == NoteLayout.list ? 'List' : 'Grid',
          onSelect: s.setNoteLayout,
        ),
        ChoiceSection<NoteSort>(
          header: 'Sort notes by',
          options: NoteSort.values,
          selected: s.noteSort,
          label: (x) => x.label,
          onSelect: s.setNoteSort,
        ),
        ChoiceSection<FolderSort>(
          header: 'Sort collections by',
          footer: 'Each collection can also have its own sort order.',
          options: FolderSort.values,
          selected: store.rootSort,
          label: (x) => x.label,
          onSelect: (x) => store.setFolderSort(null, x),
        ),
        ChoiceSection<TaskView>(
          header: 'Tasks opens to',
          options: TaskView.values,
          selected: s.defaultTaskView,
          label: (x) => x.label,
          onSelect: (x) => s.setCustomization(taskView: x),
        ),
        ChoiceSection<TaskSort>(
          header: 'Sort tasks by',
          options: TaskSort.values,
          selected: s.defaultTaskSort,
          label: (x) => x.label,
          onSelect: (x) => s.setCustomization(taskSort: x),
        ),
      ],
    );
  }
}
