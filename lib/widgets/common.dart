import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../core/haptics.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Tappable surface that gently scales down on press, the way native iOS cards respond.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
    this.scale = 0.97,
    this.haptic = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? semanticLabel;
  final double scale;
  final bool haptic;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return Semantics(
      button: enabled,
      label: widget.semanticLabel,
      excludeSemantics: widget.semanticLabel != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _set(true) : null,
        onTapUp: enabled ? (_) => _set(false) : null,
        onTapCancel: enabled ? () => _set(false) : null,
        onTap: widget.onTap == null
            ? null
            : () {
                if (widget.haptic) Haptics.light();
                widget.onTap!();
              },
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                _set(false);
                Haptics.medium();
                widget.onLongPress!();
              },
        child: AnimatedScale(
          scale: _down ? widget.scale : 1,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          child: AnimatedOpacity(
            opacity: _down ? 0.85 : 1,
            duration: const Duration(milliseconds: 140),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Rounded card with a hairline border — the basic building block of the interface.
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.color});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? c.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: c.cardBorder, width: 0.75),
      ),
      child: child,
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.actionLabel, this.onAction, this.trailing});

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page - 4, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: AppType.title3.copyWith(color: c.ink, fontSize: 19)),
            ),
          ),
          if (trailing != null) Flexible(child: trailing!),
          if (actionLabel != null)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              minimumSize: const Size(44, 32),
              onPressed: onAction,
              child: Text(actionLabel!, style: AppType.subhead.copyWith(color: c.accent)),
            ),
        ],
      ),
    );
  }
}

/// Quiet placeholder for empty lists.
class EmptyHint extends StatelessWidget {
  const EmptyHint({super.key, required this.icon, required this.message, this.actionLabel, this.onAction});

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        child: Row(
          children: [
            Icon(icon, size: 20, color: c.inkTertiary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(message, style: AppType.subhead.copyWith(color: c.inkSecondary)),
            ),
            if (actionLabel != null)
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 32),
                onPressed: onAction,
                child: Text(
                  actionLabel!,
                  style: AppType.subhead.copyWith(color: c.accent, fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Full-page empty state for top-level screens.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(20)),
              child: Icon(icon, color: c.accent, size: 30),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              style: AppType.title3.copyWith(color: c.ink),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              message,
              style: AppType.subhead.copyWith(color: c.inkSecondary),
              textAlign: TextAlign.center,
            ),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

/// Primary filled button used in onboarding and sheets.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, this.onPressed, this.icon, this.color, this.foreground});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color? color;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bg = color ?? c.accent;
    final fg = foreground ?? Theme.of(context).colorScheme.onPrimary;
    return Pressable(
      onTap: onPressed,
      semanticLabel: label,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: onPressed == null ? 0.4 : 1,
        child: Container(
          constraints: const BoxConstraints(minHeight: 54),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[Icon(icon, color: fg, size: 20), const SizedBox(width: 8)],
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: AppType.headline.copyWith(color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SecondaryButton extends StatelessWidget {
  const SecondaryButton({super.key, required this.label, this.onPressed, this.icon});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: onPressed,
      semanticLabel: label,
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.cardBorder),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[Icon(icon, color: c.ink, size: 20), const SizedBox(width: 8)],
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: AppType.headline.copyWith(color: c.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Inset grouped list, styled like iOS Settings but in the app's warm palette.
class GroupedSection extends StatelessWidget {
  const GroupedSection({super.key, this.header, this.footer, required this.children});

  final String? header;
  final String? footer;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i < children.length - 1) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(left: 54),
            child: Divider(color: c.separator),
          ),
        );
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Semantics(
                header: true,
                child: Text(header!.toUpperCase(), style: AppType.overline.copyWith(color: c.inkTertiary)),
              ),
            ),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.card),
            child: AppCard(
              padding: EdgeInsets.zero,
              child: Material(
                type: MaterialType.transparency,
                child: Column(children: rows),
              ),
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(footer!, style: AppType.footnote.copyWith(color: c.inkTertiary)),
            ),
        ],
      ),
    );
  }
}

class GroupedRow extends StatelessWidget {
  const GroupedRow({
    super.key,
    required this.icon,
    required this.title,
    this.iconColor,
    this.value,
    this.trailing,
    this.onTap,
    this.destructive = false,
    this.showChevron,
  });

  final IconData icon;
  final Color? iconColor;
  final String title;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;
  final bool? showChevron;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tint = destructive ? Theme.of(context).colorScheme.error : (iconColor ?? c.accent);
    final chevron = showChevron ?? (onTap != null && trailing == null);
    return Semantics(
      button: onTap != null,
      child: InkWell(
        highlightColor: c.fill,
        onTap: onTap == null
            ? null
            : () {
                Haptics.selection();
                onTap!();
              },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: tint.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 17, color: tint),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: AppType.body.copyWith(
                      color: destructive ? Theme.of(context).colorScheme.error : c.ink,
                      height: 1.25,
                    ),
                  ),
                ),
                if (value != null)
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text(
                        value!,
                        textAlign: TextAlign.end,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.body.copyWith(color: c.inkSecondary),
                      ),
                    ),
                  ),
                ?trailing,
                if (chevron) ...[
                  const SizedBox(width: 6),
                  Icon(CupertinoIcons.chevron_forward, size: 16, color: c.inkTertiary),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Small pill used for metadata (due date, collection, etc.).
class MetaChip extends StatelessWidget {
  const MetaChip({super.key, required this.label, this.icon, this.color});

  final String label;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = color ?? c.inkSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: (color ?? c.inkTertiary).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: fg), const SizedBox(width: 4)],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.caption.copyWith(color: fg, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows a sheet with the app's styling. Sheets are the standard way to create and edit items.
Future<T?> showAppSheet<T>(BuildContext context, {required WidgetBuilder builder, bool expand = false}) {
  Haptics.light();
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: expand ? FractionallySizedBox(heightFactor: 0.92, child: builder(ctx)) : builder(ctx),
    ),
  );
}

/// Confirmation using a native iOS action sheet.
Future<bool> confirmDestructive(
  BuildContext context, {
  required String title,
  required String action,
  String? message,
}) async {
  Haptics.medium();
  final ok = await showCupertinoModalPopup<bool>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: Text(title),
      message: message == null ? null : Text(message),
      actions: [
        CupertinoActionSheetAction(
          isDestructiveAction: true,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
      cancelButton: CupertinoActionSheetAction(
        isDefaultAction: true,
        onPressed: () => Navigator.pop(ctx, false),
        child: const Text('Cancel'),
      ),
    ),
  );
  if (ok == true) Haptics.heavy();
  return ok == true;
}

/// Watches the root navigator so toasts know whether the tab bar is on screen.
class RootRouteObserver extends NavigatorObserver {
  RootRouteObserver() {
    current = this;
  }

  /// The observer attached to the running app.
  static RootRouteObserver? current;

  /// True when nothing is pushed over the shell (so its tab bar is visible).
  static bool get tabBarVisible => !(current?.navigator?.canPop() ?? false);
}

/// Height of the Cupertino tab bar (excluding the home-indicator inset).
const _tabBarHeight = 50.0;

/// Shows a floating snackbar that clears the translucent tab bar when it's visible.
void showAppSnackBar(BuildContext context, String message, {SnackBarAction? action, Duration? duration}) {
  final view = MediaQueryData.fromView(View.of(context));
  final overTabs = RootRouteObserver.tabBarVisible;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        action: action,
        duration: duration ?? Duration(seconds: action == null ? 2 : 4),
        // Over the tabs, sit beside the floating + button (20pt inset, 56pt wide) and align with its bottom.
        margin: overTabs
            ? EdgeInsets.fromLTRB(16, 0, 20 + 56 + 10, view.padding.bottom + _tabBarHeight + 16)
            : EdgeInsets.fromLTRB(16, 0, 16, view.padding.bottom + 8),
      ),
    );
}

void showToast(BuildContext context, String message) => showAppSnackBar(context, message);

/// Folder colours, chosen to sit harmoniously in the warm palette.
Color collectionColor(BuildContext context, int index) {
  final c = context.colors;
  final dark = Theme.of(context).brightness == Brightness.dark;
  final options = [
    c.sage,
    c.blue,
    c.sand,
    dark ? const Color(0xFFD29A85) : const Color(0xFFB0705A), // clay
    dark ? const Color(0xFFAB93B6) : const Color(0xFF7D6488), // plum
    dark ? const Color(0xFFD48FAF) : const Color(0xFFA5577A), // rose
    dark ? const Color(0xFFD4B45A) : const Color(0xFFA8831F), // ochre
    dark ? const Color(0xFF7FB5B0) : const Color(0xFF4E8580), // teal
    c.inkSecondary, // stone
  ];
  return options[index % options.length];
}

const collectionColorCount = 9;
