import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/haptics.dart';
import '../premium/paywall.dart';
import '../premium/plus.dart';
import '../state/settings_store.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Three preview cards for Light, Dark and System appearance.
class ThemeModePicker extends StatelessWidget {
  const ThemeModePicker({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>();
    return Row(
      children: [
        for (final (i, m) in [ThemeMode.light, ThemeMode.dark, ThemeMode.system].indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: _ModeCard(
              mode: m,
              selected: settings.themeMode == m,
              onTap: () {
                Haptics.selection();
                settings.setThemeMode(m);
              },
            ),
          ),
        ],
      ],
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({required this.mode, required this.selected, required this.onTap});

  final ThemeMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final label = switch (mode) {
      ThemeMode.light => 'Light',
      ThemeMode.dark => 'Dark',
      ThemeMode.system => 'System',
    };

    Widget mini(Color bg, Color card, Color line) => Container(
      color: bg,
      padding: const EdgeInsets.all(7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 5,
            width: 26,
            decoration: BoxDecoration(color: line, borderRadius: BorderRadius.circular(3)),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Container(
              decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(5)),
              padding: const EdgeInsets.all(5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 4,
                    width: 30,
                    decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(2)),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    height: 3,
                    width: 22,
                    decoration: BoxDecoration(color: line, borderRadius: BorderRadius.circular(2)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    final light = mini(Palette.warmWhite, Palette.paper, Palette.softGrey);
    final dark = mini(Palette.night, Palette.nightCard, Palette.nightLine);

    return Semantics(
      selected: selected,
      button: true,
      label: '$label appearance',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        haptic: false,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              height: 86,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadius.tile + 2),
                border: Border.all(color: selected ? c.accent : c.cardBorder, width: selected ? 2 : 1),
              ),
              padding: const EdgeInsets.all(3),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.tile - 1),
                child: switch (mode) {
                  ThemeMode.light => light,
                  ThemeMode.dark => dark,
                  ThemeMode.system => Row(
                    children: [
                      Expanded(
                        child: ClipRect(
                          child: OverflowBox(alignment: Alignment.centerLeft, maxWidth: 200, child: light),
                        ),
                      ),
                      Expanded(
                        child: ClipRect(
                          child: OverflowBox(alignment: Alignment.centerRight, maxWidth: 200, child: dark),
                        ),
                      ),
                    ],
                  ),
                },
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 150),
                  child: Icon(
                    selected ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                    key: ValueKey(selected),
                    size: 18,
                    color: selected ? c.accent : c.inkTertiary,
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(label, style: AppType.subhead.copyWith(color: c.ink)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Row of accent colour swatches.
class AccentPicker extends StatelessWidget {
  const AccentPicker({super.key, this.includePlus = true});

  /// Whether to offer Notes Plus accents (off during onboarding).
  final bool includePlus;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>();
    final c = context.colors;
    final brightness = Theme.of(context).brightness;
    final isPlus = context.watch<PlusStore?>()?.isPlus ?? false;
    return Wrap(
      spacing: 14,
      runSpacing: 12,
      children: [
        for (final a in AccentColor.values)
          if (includePlus || !a.plus)
            Semantics(
              selected: settings.accent == a,
              button: true,
              label: '${a.label} accent${a.plus && !isPlus ? ', Notes Plus' : ''}',
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () async {
                  Haptics.selection();
                  if (a.plus && !await requirePlus(context, PlusFeature.themes)) return;
                  settings.setAccent(a);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 40,
                  height: 40,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: settings.accent == a ? a.resolve(brightness) : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      color: a.resolve(brightness),
                      shape: BoxShape.circle,
                      border: Border.all(color: c.cardBorder, width: 0.5),
                    ),
                    child: a.plus && !isPlus
                        ? const Icon(CupertinoIcons.lock_fill, size: 13, color: Color(0xEEFFFFFF))
                        : null,
                  ),
                ),
              ),
            ),
      ],
    );
  }
}
