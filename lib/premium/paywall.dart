import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../core/haptics.dart';
import '../features/onboarding/onboarding_flow.dart' show AppMark;
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'plus.dart';

/// Returns true if Plus is active; otherwise shows the paywall (highlighting [feature]) and
/// returns whether the user ended up with Plus.
Future<bool> requirePlus(BuildContext context, PlusFeature feature) async {
  final plus = context.read<PlusStore>();
  if (plus.isPlus) return true;
  await showPaywall(context, feature: feature);
  return plus.isPlus;
}

Future<void> showPaywall(BuildContext context, {PlusFeature? feature}) {
  context.read<PlusStore>().loadProducts();
  return showAppSheet(context, expand: true, builder: (_) => Paywall(highlight: feature));
}

/// Small "PLUS" label shown next to Plus features for people without it.
class PlusBadge extends StatelessWidget {
  const PlusBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (context.watch<PlusStore>().isPlus) return const SizedBox.shrink();
    return Semantics(
      label: 'Notes Plus feature',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: c.sand.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(5)),
        child: Text(
          'PLUS',
          textScaler: TextScaler.noScaling,
          style: AppType.caption.copyWith(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: c.ink),
        ),
      ),
    );
  }
}

class Paywall extends StatefulWidget {
  const Paywall({super.key, this.highlight});
  final PlusFeature? highlight;

  @override
  State<Paywall> createState() => _PaywallState();
}

class _PaywallState extends State<Paywall> {
  String? _selected;

  static String _periodLabel(PlusProduct p) => switch (p.period) {
    'year' => 'Yearly',
    'month' => 'Monthly',
    'week' => 'Weekly',
    _ => 'Lifetime',
  };

  static String _priceLine(PlusProduct p) => switch (p.period) {
    'year' => '${p.price} / year',
    'month' => '${p.price} / month',
    'week' => '${p.price} / week',
    _ => '${p.price} once',
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final plus = context.watch<PlusStore>();
    final products = plus.products;
    final selected = products.where((p) => p.id == _selected).firstOrNull ?? products.firstOrNull;
    final features = [
      if (widget.highlight != null) widget.highlight!,
      ...PlusFeature.values.where((f) => f != widget.highlight),
    ];

    if (plus.isPlus) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.page),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const AppMark(size: 56),
              const SizedBox(height: 16),
              Text('You have Notes Plus', style: AppType.title2.copyWith(color: c.ink)),
              const SizedBox(height: 6),
              Text('Thank you for supporting the app.', style: AppType.subhead.copyWith(color: c.inkSecondary)),
              const SizedBox(height: 24),
              PrimaryButton(label: 'Done', onPressed: () => Navigator.pop(context)),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 16),
            children: [
              const Center(child: AppMark(size: 56)),
              const SizedBox(height: 14),
              Center(
                child: Text('Notes Plus', style: AppType.title1.copyWith(color: c.ink)),
              ),
              const SizedBox(height: 6),
              Center(
                child: Text(
                  'Extras for people who live in their notes.',
                  textAlign: TextAlign.center,
                  style: AppType.subhead.copyWith(color: c.inkSecondary),
                ),
              ),
              const SizedBox(height: 20),
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    for (final f in features)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(f.icon, size: 20, color: f == widget.highlight ? c.accent : c.inkSecondary),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    f.title,
                                    style: AppType.headline.copyWith(
                                      color: f == widget.highlight ? c.accent : c.ink,
                                      fontSize: 16,
                                    ),
                                  ),
                                  Text(f.description, style: AppType.footnote.copyWith(color: c.inkSecondary)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              InfoBox(
                title: 'Always free',
                body:
                    'Writing and editing notes, tasks, folders, tags, search, reminders, iCloud sync, Face ID and '
                    'locked notes, Markdown export and backups. If Plus ends, everything you made stays yours.',
              ),
              const SizedBox(height: 20),
              if (plus.productsUnavailable)
                Text(
                  'Purchases aren\'t available right now. Check your connection, or try again later.',
                  textAlign: TextAlign.center,
                  style: AppType.subhead.copyWith(color: c.inkSecondary),
                )
              else if (products.isEmpty)
                const Center(child: CupertinoActivityIndicator())
              else
                for (final p in products)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Semantics(
                      selected: p == selected,
                      button: true,
                      label: '${_periodLabel(p)}, ${_priceLine(p)}${p.trial == null ? '' : ', ${p.trial} free trial'}',
                      excludeSemantics: true,
                      child: GestureDetector(
                        onTap: () {
                          Haptics.selection();
                          setState(() => _selected = p.id);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: p == selected ? c.accentSoft : c.card,
                            borderRadius: BorderRadius.circular(AppRadius.card),
                            border: Border.all(
                              color: p == selected ? c.accent : c.cardBorder,
                              width: p == selected ? 2 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                p == selected ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                                color: p == selected ? c.accent : c.inkTertiary,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(_periodLabel(p), style: AppType.headline.copyWith(color: c.ink)),
                                    if (p.trial != null)
                                      Text(
                                        '${p.trial} free, then ${_priceLine(p)}',
                                        style: AppType.footnote.copyWith(color: c.accent, fontWeight: FontWeight.w600),
                                      ),
                                  ],
                                ),
                              ),
                              Text(
                                _priceLine(p),
                                style: AppType.subhead.copyWith(color: c.ink, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              const SizedBox(height: 4),
              Text(
                'Subscriptions renew automatically unless cancelled at least 24 hours before the end of the period. '
                'Manage or cancel any time in Settings › Apple Account › Subscriptions. Lifetime is a one-time purchase.',
                style: AppType.caption.copyWith(color: c.inkTertiary),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 8, AppSpace.page, 8),
            child: Column(
              children: [
                PrimaryButton(
                  label: selected == null
                      ? 'Unavailable'
                      : selected.trial != null
                      ? 'Start ${selected.trial} free trial'
                      : 'Continue',
                  onPressed: selected == null || plus.busy
                      ? null
                      : () async {
                          final msg = await plus.buy(selected);
                          if (!context.mounted) return;
                          if (msg == null) {
                            Haptics.medium();
                            Navigator.pop(context);
                            showAppSnackBar(context, 'Welcome to Notes Plus');
                          } else if (msg.isNotEmpty) {
                            showAppSnackBar(context, msg);
                          }
                        },
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
                        onPressed: plus.busy
                            ? null
                            : () async {
                                final msg = await plus.restore();
                                if (context.mounted) showAppSnackBar(context, msg);
                              },
                        child: Text(
                          'Restore Purchases',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.footnote.copyWith(color: c.inkSecondary),
                        ),
                      ),
                    ),
                    Flexible(
                      child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
                        onPressed: () => Navigator.pop(context),
                        child: Text(
                          'Not now',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.footnote.copyWith(color: c.inkSecondary),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class InfoBox extends StatelessWidget {
  const InfoBox({super.key, required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(AppRadius.tile)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppType.headline.copyWith(color: c.ink, fontSize: 15)),
          const SizedBox(height: 4),
          Text(body, style: AppType.footnote.copyWith(color: c.inkSecondary)),
        ],
      ),
    );
  }
}
