import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../sync/sync_engine.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/large_title_page.dart';

/// A settings sub-page: large title and grouped sections.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LargeTitlePage(
    title: title,
    previousPageTitle: 'Settings',
    slivers: [
      const SliverToBoxAdapter(child: SizedBox(height: 12)),
      for (final c in children) SliverToBoxAdapter(child: c),
    ],
  );
}

void pushSettings(BuildContext context, Widget page) =>
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => page));

/// A row with a switch.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.iconColor,
  });

  final IconData icon;
  final String title;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) => GroupedRow(
    icon: icon,
    iconColor: iconColor,
    title: title,
    trailing: CupertinoSwitch(value: value, activeTrackColor: context.colors.accent, onChanged: onChanged),
  );
}

/// A row that picks one of several options with a checkmark list.
class ChoiceSection<T> extends StatelessWidget {
  const ChoiceSection({
    super.key,
    this.header,
    this.footer,
    required this.options,
    required this.selected,
    required this.label,
    required this.onSelect,
    this.trailing,
  });

  final String? header;
  final String? footer;
  final List<T> options;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelect;

  /// Optional per-option trailing widget (e.g. a Plus badge).
  final Widget? Function(T)? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GroupedSection(
      header: header,
      footer: footer,
      children: [
        for (final o in options)
          Semantics(
            selected: o == selected,
            child: GroupedRow(
              icon: o == selected ? CupertinoIcons.checkmark_alt : CupertinoIcons.circle,
              iconColor: o == selected ? c.accent : c.inkTertiary,
              title: label(o),
              trailing: trailing?.call(o),
              showChevron: false,
              onTap: () => onSelect(o),
            ),
          ),
      ],
    );
  }
}

/// Compact sync status: icon + short label, for Settings and the Home header.
class SyncStatusIcon extends StatelessWidget {
  const SyncStatusIcon({super.key, this.size = 20});
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sync = context.watch<SyncEngine>();
    final (icon, color) = switch (sync.phase) {
      SyncPhase.idle => (CupertinoIcons.cloud_fill, c.accent),
      SyncPhase.syncing => (CupertinoIcons.arrow_2_circlepath, c.blue),
      SyncPhase.offline => (CupertinoIcons.cloud, c.inkTertiary),
      SyncPhase.error => (CupertinoIcons.exclamationmark_circle, Theme.of(context).colorScheme.error),
      SyncPhase.noAccount || SyncPhase.notConfigured => (CupertinoIcons.cloud, c.inkTertiary),
      SyncPhase.off => (CupertinoIcons.cloud, c.inkTertiary),
    };
    return Icon(icon, size: size, color: color, semanticLabel: syncLabel(sync));
  }
}

String syncLabel(SyncEngine sync) => switch (sync.phase) {
  SyncPhase.off => 'Off',
  SyncPhase.notConfigured => 'Not set up',
  SyncPhase.noAccount => 'iCloud not signed in',
  SyncPhase.syncing => 'Syncing…',
  SyncPhase.offline => 'Waiting for network',
  SyncPhase.error => 'Needs attention',
  SyncPhase.idle => sync.lastSync == null ? 'Up to date' : 'Synced ${Fmt.ago(sync.lastSync!).toLowerCase()}',
};

/// A titled paragraph of explanation inside a card.
class InfoCard extends StatelessWidget {
  const InfoCard({super.key, required this.icon, required this.title, required this.body, this.color});

  final IconData icon;
  final String title;
  final String body;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 16),
      child: AppCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: color ?? c.accent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppType.headline.copyWith(color: c.ink)),
                  const SizedBox(height: 4),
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
