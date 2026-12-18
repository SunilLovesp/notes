import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'features/onboarding/onboarding_flow.dart';
import 'features/shell/app_shell.dart';
import 'main.dart' show applyPendingNotificationActions;
import 'navigation.dart';
import 'premium/plus.dart';
import 'services/native_bridge.dart';
import 'services/system_integration.dart';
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
    final integration = context.read<SystemIntegration?>();
    final settings = context.read<SettingsStore>();
    if (integration != null) {
      integration.start();
      settings.addListener(integration.schedulePublish);
    }
    // Links from widgets, Siri and Shortcuts; items queued by the Share extension and Siri.
    NativeBridge.on('openLink', (raw) {
      final link = AppLink.parse('$raw');
      if (link != null) openAppLink(link);
    });
    NativeBridge.on('inboxChanged', (_) => _importInbox());
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _importInbox();
      for (final raw in await NativeBridge.linksReady()) {
        final link = AppLink.parse(raw);
        if (link != null) await openAppLink(link);
      }
    });
    void suspend() {
      store.flush();
      integration?.publish();
    }

    _lifecycle = AppLifecycleListener(
      onInactive: store.flush,
      onHide: suspend,
      onPause: store.flush,
      onDetach: store.flush,
      // Apply notification actions chosen while the app was in the background.
      onResume: () {
        applyPendingNotificationActions(store);
        _importInbox();
        context.read<SyncEngine?>()?.onResume();
      },
    );
  }

  Future<void> _importInbox() async {
    final integration = context.read<SystemIntegration?>();
    if (integration == null) return;
        final result = await integration.importInbox();
    final ctx = rootNavigatorKey.currentContext;
    // Saved either way; the confirmation waits until onboarding is out of the way.
    if (!mounted || !context.read<SettingsStore>().onboardingComplete) return;
    if (result.message != null && ctx != null && ctx.mounted) showAppSnackBar(ctx, result.message!);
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
