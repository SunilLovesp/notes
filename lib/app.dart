import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'features/onboarding/onboarding_flow.dart';
import 'features/shell/app_shell.dart';
import 'main.dart' show applyPendingNotificationActions;
import 'navigation.dart';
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
      onResume: () => applyPendingNotificationActions(store),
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
    return MaterialApp(
      title: 'Notes',
      debugShowCheckedModeBanner: false,
      themeMode: settings.themeMode,
      theme: AppTheme.build(Brightness.light, settings.accent),
      darkTheme: AppTheme.build(Brightness.dark, settings.accent),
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
