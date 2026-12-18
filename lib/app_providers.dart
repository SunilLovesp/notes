import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

import 'intelligence/intelligence.dart';
import 'premium/plus.dart';
import 'services/system_integration.dart';
import 'state/version_history.dart';
import 'security/app_lock.dart';
import 'security/authenticator.dart';
import 'security/note_lock.dart';
import 'security/secure_store.dart';
import 'services/auth_service.dart';
import 'state/settings_store.dart';
import 'state/workspace_store.dart';
import 'sync/sync_engine.dart';

/// Everything the app provides to its widgets. Tests pass fakes for the device services.
List<SingleChildWidget> appProviders({
  required SettingsStore settings,
  required WorkspaceStore workspace,
  SyncEngine? sync,
  Authenticator? authenticator,
  SecureStore? secure,
  PlusStore? plus,
  IntelligenceServices intelligence = IntelligenceServices.none,
  SystemIntegration? integration,
}) {
  final auth = authenticator ?? DeviceAuthenticator();
  return [
    ChangeNotifierProvider.value(value: settings),
    ChangeNotifierProvider.value(value: workspace),
    ChangeNotifierProvider<SyncEngine>(
      create: (_) =>
          sync ?? (SyncEngine(store: workspace, transport: CloudKitTransport())..setEnabled(settings.iCloudSync)),
    ),
    ChangeNotifierProvider(
      create: (_) => AppLockController(settings: settings, auth: auth, store: workspace),
    ),
    Provider(
      create: (_) => NoteLockService(secure: secure ?? KeychainStore(), auth: auth),
    ),
    Provider<Authenticator>.value(value: auth),
    ChangeNotifierProvider<VersionHistory>.value(value: workspace.history),
    // Extension point for future intelligence features; none exist in version one.
    Provider<IntelligenceServices>.value(value: intelligence),
    Provider<SystemIntegration?>.value(value: integration),
    ChangeNotifierProvider<PlusStore>(create: (_) => plus ?? PlusStore(settings.prefs, FakeStoreBackend())),
    Provider(create: (_) => AuthService()),
  ];
}
