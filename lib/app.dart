import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'features/onboarding/onboarding_flow.dart';
import 'features/shell/app_shell.dart';
import 'main.dart' show applyPendingNotificationActions;
import 'navigation.dart';
import 'premium/plus.dart';
import 'theme/app_colors.dart';
import 'security/app_lock.dart';
import 'sync/sync_engine.dart';
import 'state/settings_store.dart';
import 'state/workspace_store.dart';
import 'theme/app_theme.dart';
import 'widgets/common.dart';

class NotesApp extends StatefulWidget {
  const NotesApp({super.key});

  @override
  State<NotesApp> createState() => _NotesAppState();
}

class _NotesAppState extends State<NotesApp> {
  final _routeObserver = RootRouteObserver();
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Write pending edits whenever the app might be suspended or closed.
    final store = context.read<WorkspaceStore>();
    _lifecycle = AppLifecycleListener(
      onInactive: store.flush,
      onHide: store.flush,
      onPause: store.flush,
      onDetach: store.flush,
      // Apply notification actions chosen while the app was in the background.
      onResume: () {
        applyPendingNotificationActions(store);
        context.read<SyncEngine?>()?.onResume();
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>();
    // Plus themes apply only while Plus is active; otherwise the free defaults are used.
    final isPlus = context.watch<PlusStore?>()?.isPlus ?? false;
    final tone = isPlus || !settings.tone.plus ? settings.tone : ThemeTone.warm;
    final accent = isPlus || !settings.accent.plus ? settings.accent : AccentColor.sage;
    return MaterialApp(
      title: 'Notes',
      debugShowCheckedModeBanner: false,
      themeMode: settings.themeMode,
      theme: AppTheme.build(Brightness.light, accent, tone),
      darkTheme: AppTheme.build(Brightness.dark, accent, tone),
      // The lock screen and app-switcher cover sit above every route, including sheets.
      builder: (context, child) => AppLockGate(child: child ?? const SizedBox.shrink()),
      themeAnimationDuration: const Duration(milliseconds: 300),
      themeAnimationCurve: Curves.easeOut,
      navigatorKey: rootNavigatorKey,
      navigatorObservers: [_routeObserver],
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 500),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        child: settings.onboardingComplete
            ? const AppShell(key: ValueKey('shell'))
            : const OnboardingFlow(key: ValueKey('onboarding')),
      ),
    );
  }
}
