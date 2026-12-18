import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/haptics.dart';
import '../features/onboarding/onboarding_flow.dart' show AppMark;
import '../state/settings_store.dart';
import '../state/workspace_store.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'authenticator.dart';

/// App-level lock (Face ID / Touch ID with passcode fallback) and the app-switcher cover.
///
/// This is device-level protection: it controls access to the app on this phone. It is not
/// encryption of your data.
class AppLockController extends ChangeNotifier with WidgetsBindingObserver {
  AppLockController({required this.settings, required this.auth, required this.store}) {
    locked = settings.appLockEnabled;
    WidgetsBinding.instance.addObserver(this);
  }

  final SettingsStore settings;
  final Authenticator auth;
  final WorkspaceStore store;

  bool locked = false;

  /// Content is hidden (app switcher snapshot, or while locked).
  bool obscured = false;
  bool _authenticating = false;
  DateTime? _backgroundedAt;
  String? message;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_authenticating) return; // the Face ID sheet itself makes the app inactive
    switch (state) {
      case AppLifecycleState.inactive:
        if (settings.appLockEnabled || settings.hideInAppSwitcher) {
          obscured = true;
          notifyListeners();
        }
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        _backgroundedAt ??= DateTime.now();
        // Close any open locked notes when leaving the app.
        store.sealAll();
      case AppLifecycleState.resumed:
        final away = _backgroundedAt == null ? Duration.zero : DateTime.now().difference(_backgroundedAt!);
        _backgroundedAt = null;
        if (settings.appLockEnabled && !locked && away >= Duration(minutes: settings.lockAfterMinutes)) {
          locked = true;
        }
        obscured = false;
        notifyListeners();
        if (locked) unlock();
      case AppLifecycleState.detached:
        break;
    }
  }

  Future<void> unlock() async {
    if (_authenticating) return;
    _authenticating = true;
    message = null;
    notifyListeners();
    final r = await auth.authenticate('Unlock Notes');
    _authenticating = false;
    switch (r) {
      case AuthResult.ok:
        locked = false;
        Haptics.light();
      case AuthResult.passcodeNotSet:
        // iOS can't verify the owner without a passcode; don't lock people out of their notes.
        locked = false;
        message = 'Set a device passcode to keep App Lock working.';
      case AuthResult.lockout:
        message = 'Too many attempts. Unlock your iPhone with its passcode, then try again.';
      case AuthResult.cancelled:
        break;
      case AuthResult.unavailable:
        locked = false;
      case AuthResult.failed:
        message = 'Couldn\'t verify. Try again.';
    }
    notifyListeners();
  }

  /// Turning the lock on requires proving you can unlock.
  Future<String?> setEnabled(bool on) async {
    if (on) {
      final info = await auth.info();
      if (info.passcodeNotSet) return 'Set a passcode for this iPhone first (Settings › Face ID & Passcode).';
      final r = await auth.authenticate('Turn on App Lock');
      if (r != AuthResult.ok) return r == AuthResult.cancelled ? null : 'Couldn\'t verify.';
    }
    settings.setSecurity(appLock: on);
    return null;
  }
}

/// Covers the app with the lock screen or a privacy cover when needed.
class AppLockGate extends StatelessWidget {
  const AppLockGate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final lock = context.watch<AppLockController?>();
    if (lock == null) return child;
    return Stack(
      children: [
        child,
        if (lock.locked)
          const Positioned.fill(child: _LockScreen())
        else if (lock.obscured)
          const Positioned.fill(child: _PrivacyCover()),
      ],
    );
  }
}

class _PrivacyCover extends StatelessWidget {
  const _PrivacyCover();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ColoredBox(
      color: c.background,
      child: const Center(child: AppMark(size: 64)),
    );
  }
}

class _LockScreen extends StatelessWidget {
  const _LockScreen();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lock = context.watch<AppLockController>();
    return Material(
      color: c.background,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            children: [
              const Spacer(),
              const AppMark(size: 64),
              const SizedBox(height: 24),
              Semantics(
                header: true,
                child: Text('Notes is locked', style: AppType.title2.copyWith(color: c.ink)),
              ),
              const SizedBox(height: 8),
              Text('Unlock with Face ID or your passcode.', style: AppType.subhead.copyWith(color: c.inkSecondary)),
              if (lock.message != null) ...[
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    lock.message!,
                    textAlign: TextAlign.center,
                    style: AppType.footnote.copyWith(color: c.inkSecondary),
                  ),
                ),
              ],
              const Spacer(),
              PrimaryButton(label: 'Unlock', onPressed: lock.unlock),
            ],
          ),
        ),
      ),
    );
  }
}
