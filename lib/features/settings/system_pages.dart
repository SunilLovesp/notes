import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../state/settings_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'settings_widgets.dart';

/// Home Screen / Lock Screen widgets, the Share Sheet, and Siri & Shortcuts.
class WidgetsSiriPage extends StatelessWidget {
  const WidgetsSiriPage({super.key});

  static const phrases = [
    ('New note in Notes', CupertinoIcons.square_pencil),
    ('Add a task in Notes', CupertinoIcons.checkmark_circle),
    ('Search Notes', CupertinoIcons.search),
    ('Show my tasks in Notes', CupertinoIcons.list_bullet),
    ('Open “note name” in Notes', CupertinoIcons.doc_text),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.watch<SettingsStore>();
    return SettingsPage(
      title: 'Widgets & Siri',
      children: [
        GroupedSection(
          header: 'Widgets',
          footer: s.appLockEnabled
              ? 'App Lock is on, so widgets don\'t show any note or task content. Locked notes never appear in '
                    'widgets or Siri.'
              : 'Widgets can appear on the Lock Screen, where iOS hides their content until you unlock if you\'ve set '
                    'it to. Locked notes never appear in widgets or Siri.',
          children: [
            SwitchRow(
              icon: CupertinoIcons.square_grid_2x2,
              title: 'Show content in widgets',
              value: s.widgetContent,
              onChanged: (v) {
                Haptics.selection();
                s.setWidgetContent(v);
              },
            ),
          ],
        ),
        _Info(
          icon: CupertinoIcons.plus_rectangle_on_rectangle,
          title: 'Add a widget',
          body:
              'Touch and hold the Home Screen or Lock Screen, tap Edit, then Add Widget, and choose Notes: '
              'Quick Note, Recent Notes or Today\'s Tasks. Tick tasks off right on the widget.',
        ),
        _Info(
          icon: CupertinoIcons.share,
          title: 'Share Sheet',
          body: 'Choose Notes in any app\'s Share Sheet to save text, links, photos or files as a new note.',
        ),
        GroupedSection(
          header: 'Siri & Shortcuts',
          footer:
              'These also appear in the Shortcuts app. Because Apple\'s Notes app has the same name, Siri may send '
              '“Notes” requests there; running them from Shortcuts always works.',
          children: [
            for (final (phrase, icon) in phrases)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                child: Row(
                  children: [
                    Icon(icon, size: 20, color: c.accent),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text('“$phrase”', style: AppType.body.copyWith(color: c.ink)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _Info extends StatelessWidget {
  const _Info({required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 20),
      child: AppCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: c.accent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppType.headline.copyWith(color: c.ink)),
                  const SizedBox(height: 2),
                  Text(body, style: AppType.subhead.copyWith(color: c.inkSecondary)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
