import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/haptics.dart';
import '../../premium/paywall.dart';
import '../../premium/plus.dart';
import '../../services/native_bridge.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'settings_widgets.dart';

/// Card at the top of Settings: an invitation without Plus, the plan with it.
class PlusCard extends StatelessWidget {
  const PlusCard({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final plus = context.watch<PlusStore>();
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 20),
      child: Pressable(
        semanticLabel: plus.isPlus ? 'Notes Plus, ${plus.planLabel ?? 'active'}' : 'Notes Plus. Learn more',
        onTap: () => pushSettings(context, const PlusPage()),
        child: AppCard(
          color: Color.alphaBlend(c.sand.withValues(alpha: 0.16), c.card),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.sand.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(CupertinoIcons.sparkles, color: c.ink),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Notes Plus', style: AppType.headline.copyWith(color: c.ink)),
                    Text(
                      plus.isPlus
                          ? (plus.planLabel ?? 'Active')
                          : 'More themes, app icons, version history, PDF export and more',
                      style: AppType.footnote.copyWith(color: c.inkSecondary),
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

class PlusPage extends StatelessWidget {
  const PlusPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final plus = context.watch<PlusStore>();
    return SettingsPage(
      title: 'Notes Plus',
      children: [
        GroupedSection(
          header: 'Status',
          children: [
            GroupedRow(
              icon: plus.isPlus ? CupertinoIcons.checkmark_seal_fill : CupertinoIcons.sparkles,
              title: plus.isPlus ? 'Active' : 'Not subscribed',
              value: plus.isPlus ? null : 'Free',
              showChevron: false,
            ),
            if (plus.isPlus && plus.planLabel != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(56, 0, 16, 12),
                child: Text(plus.planLabel!, style: AppType.footnote.copyWith(color: c.inkSecondary)),
              ),
            if (!plus.isPlus)
              GroupedRow(icon: CupertinoIcons.star, title: 'See plans', onTap: () => showPaywall(context)),
            GroupedRow(
              icon: CupertinoIcons.arrow_clockwise,
              title: 'Restore Purchases',
              trailing: plus.busy ? const CupertinoActivityIndicator() : null,
              onTap: plus.busy
                  ? null
                  : () async {
                      final msg = await plus.restore();
                      if (context.mounted) showAppSnackBar(context, msg);
                    },
            ),
            if (plus.isPlus && !plus.debugUnlocked)
              GroupedRow(
                icon: CupertinoIcons.creditcard,
                title: 'Manage Subscription',
                onTap: () => launchUrl(
                  Uri.parse('https://apps.apple.com/account/subscriptions'),
                  mode: LaunchMode.externalApplication,
                ),
              ),
          ],
        ),
        GroupedSection(
          header: 'Included',
          children: [
            for (final f in PlusFeature.values)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(f.icon, size: 20, color: c.accent),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(f.title, style: AppType.body.copyWith(color: c.ink)),
                          Text(f.description, style: AppType.footnote.copyWith(color: c.inkSecondary)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 24),
          child: InfoBox(
            title: 'Always free',
            body:
                'Writing and editing notes, tasks, collections, tags, search, reminders, Face ID and locked notes, '
                'iCloud sync, Markdown export and backups. If Plus ends, nothing you created is locked away — '
                'themes, fonts and Home widgets go back to the defaults until you subscribe again.',
          ),
        ),
        if (devUnlockAvailable)
          GroupedSection(
            header: 'Developer',
            footer: 'Only in development builds. Unlocks Plus without a purchase so the features can be tested.',
            children: [
              SwitchRow(
                icon: CupertinoIcons.hammer,
                title: 'Unlock Plus for testing',
                value: plus.debugUnlocked,
                onChanged: (v) {
                  Haptics.selection();
                  plus.setDebugUnlock(v);
                },
              ),
            ],
          ),
      ],
    );
  }
}

/// Alternate app icons. Names match the icon sets in ios/Runner/Assets.xcassets.
enum AppIconChoice {
  standard(null, 'Default', 'AppIcon'),
  midnight('AppIcon-Midnight', 'Midnight', 'AppIcon-Midnight'),
  sage('AppIcon-Sage', 'Sage', 'AppIcon-Sage'),
  sand('AppIcon-Sand', 'Sand', 'AppIcon-Sand'),
  ocean('AppIcon-Ocean', 'Ocean', 'AppIcon-Ocean');

  const AppIconChoice(this.iosName, this.label, this.asset);
  final String? iosName;
  final String label;
  final String asset;

  String get preview => 'assets/icons/$asset.png';
  bool get plus => this != AppIconChoice.standard;
}

class AppIconPage extends StatefulWidget {
  const AppIconPage({super.key});

  @override
  State<AppIconPage> createState() => _AppIconPageState();
}

class _AppIconPageState extends State<AppIconPage> {
  AppIconChoice _current = AppIconChoice.standard;

  @override
  void initState() {
    super.initState();
    NativeBridge.currentAppIcon().then((name) {
      if (!mounted) return;
      setState(() => _current = AppIconChoice.values.firstWhere((i) => i.iosName == name, orElse: () => _current));
    });
  }

  Future<void> _choose(AppIconChoice icon) async {
    if (icon == _current) return;
    if (icon.plus && !await requirePlus(context, PlusFeature.appIcons)) return;
    Haptics.selection();
    final ok = await NativeBridge.setAppIcon(icon.iosName);
    if (!mounted) return;
    if (ok) {
      setState(() => _current = icon);
    } else {
      showAppSnackBar(context, 'Couldn\'t change the app icon');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isPlus = context.watch<PlusStore>().isPlus;
    return SettingsPage(
      title: 'App Icon',
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
          child: Wrap(
            spacing: 16,
            runSpacing: 20,
            children: [
              for (final icon in AppIconChoice.values)
                Semantics(
                  button: true,
                  selected: icon == _current,
                  label: '${icon.label} app icon${icon.plus && !isPlus ? ', Notes Plus' : ''}',
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () => _choose(icon),
                    child: SizedBox(
                      width: 92,
                      child: Column(
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: icon == _current ? c.accent : Colors.transparent, width: 2.5),
                            ),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(19),
                                  child: Image.asset(icon.preview, width: 80, height: 80),
                                ),
                                if (icon.plus && !isPlus)
                                  Positioned(
                                    right: -6,
                                    top: -6,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(5)),
                                      child: const PlusBadge(),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            icon.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: AppType.subhead.copyWith(
                              color: c.ink,
                              fontWeight: icon == _current ? FontWeight.w700 : FontWeight.w500,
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
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page + 4, 24, AppSpace.page, 0),
          child: Text(
            'iOS shows a short confirmation when the icon changes.',
            style: AppType.footnote.copyWith(color: c.inkTertiary),
          ),
        ),
      ],
    );
  }
}
