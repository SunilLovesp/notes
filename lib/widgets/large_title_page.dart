import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Page with a native iOS collapsing large title.
class LargeTitlePage extends StatelessWidget {
  const LargeTitlePage({
    super.key,
    required this.title,
    required this.slivers,
    this.trailing,
    this.leading,
    this.previousPageTitle,
    this.bottomPadding = 120,
  });

  final String title;
  final List<Widget> slivers;
  final Widget? trailing;
  final Widget? leading;
  final String? previousPageTitle;

  /// Leaves room for the floating quick-create button and tab bar.
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      backgroundColor: c.background,
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: Text(title),
            leading: leading,
            previousPageTitle: previousPageTitle,
            trailing: trailing,
            backgroundColor: c.background.withValues(alpha: 0.86),
            border: Border(bottom: BorderSide(color: c.separator.withValues(alpha: 0.6), width: 0.5)),
            stretch: true,
          ),
          ...slivers,
          SliverToBoxAdapter(child: SizedBox(height: bottomPadding)),
        ],
      ),
    );
  }
}

/// Icon button sized for the navigation bar with a VoiceOver label.
class NavIconButton extends StatelessWidget {
  const NavIconButton({super.key, required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    button: true,
    excludeSemantics: true,
    child: CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      minimumSize: const Size(40, 44),
      onPressed: onPressed,
      child: Icon(icon, size: 24, color: context.colors.accent),
    ),
  );
}
