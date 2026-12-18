import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../premium/paywall.dart';
import '../../premium/plus.dart';
import '../../state/settings_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

Future<void> showCustomizeDashboard(BuildContext context) =>
    showAppSheet(context, expand: true, builder: (_) => const CustomizeDashboardSheet());

/// Lets users show, hide and reorder Home sections.
class CustomizeDashboardSheet extends StatelessWidget {
  const CustomizeDashboardSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final settings = context.watch<SettingsStore>();
    final isPlus = context.watch<PlusStore>().isPlus;
    final order = settings.dashboardOrder;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text('Customize Home', style: AppType.title2.copyWith(color: c.ink)),
              ),
              CupertinoButton(
                onPressed: () {
                  Haptics.selection();
                  settings.resetDashboard();
                },
                child: Text('Reset', style: AppType.body.copyWith(color: c.inkSecondary)),
              ),
              CupertinoButton(
                onPressed: () => Navigator.pop(context),
                child: Text(
                  'Done',
                  style: AppType.body.copyWith(color: c.accent, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 12),
          child: Text(
            'Drag to reorder. Turn sections off to hide them.',
            style: AppType.subhead.copyWith(color: c.inkSecondary),
          ),
        ),
        Expanded(
          child: ReorderableListView.builder(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 32),
            buildDefaultDragHandles: false,
            itemCount: order.length,
            onReorderStart: (_) => Haptics.medium(),
            onReorderItem: (a, b) {
              Haptics.selection();
              settings.reorderSection(a, b);
            },
            proxyDecorator: (child, _, anim) => AnimatedBuilder(
              animation: anim,
              builder: (_, child) => Transform.scale(
                scale: 1 + 0.03 * Curves.easeOut.transform(anim.value),
                child: Material(
                  color: Colors.transparent,
                  elevation: 8 * anim.value,
                  shadowColor: Colors.black.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(AppRadius.tile),
                  child: child,
                ),
              ),
              child: child,
            ),
            itemBuilder: (context, i) {
              final s = order[i];
              final locked = s.premium && !isPlus;
              final visible = !settings.hiddenSections.contains(s) && !locked;
              return Padding(
                key: ValueKey(s),
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  padding: const EdgeInsets.fromLTRB(4, 6, 12, 6),
                  child: Row(
                    children: [
                      ReorderableDelayedDragStartListener(
                        index: i,
                        child: Semantics(
                          label: 'Reorder ${s.title}',
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Icon(CupertinoIcons.line_horizontal_3, color: c.inkTertiary, size: 20),
                          ),
                        ),
                      ),
                      Expanded(
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
                          opacity: visible ? 1 : 0.45,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(s.title, style: AppType.headline.copyWith(color: c.ink)),
                                  ),
                                  if (s.premium) ...[const SizedBox(width: 6), const PlusBadge()],
                                ],
                              ),
                              Text(s.subtitle, style: AppType.footnote.copyWith(color: c.inkSecondary)),
                            ],
                          ),
                        ),
                      ),
                      Semantics(
                        label: 'Show ${s.title}',
                        child: CupertinoSwitch(
                          value: visible,
                          activeTrackColor: c.accent,
                          onChanged: (v) async {
                            Haptics.selection();
                            if (v && locked && !await requirePlus(context, PlusFeature.widgets)) return;
                            settings.setSectionVisible(s, v);
                          },
                        ),
                      ),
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
