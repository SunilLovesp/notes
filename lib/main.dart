import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'services/attachments.dart';
import 'services/auth_service.dart';
import 'services/sync_service.dart';
import 'state/settings_store.dart';
import 'state/workspace_storage.dart';
import 'state/workspace_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final prefs = await SharedPreferences.getInstance();
  final supportDir = (await getApplicationSupportDirectory()).path;
  await Attachments.init(supportDir);

  final storage = FileWorkspaceStorage(supportDir);
  // Earlier versions kept the workspace in shared_preferences; move it into the file once.
  const legacyKey = 'workspace.v1';
  final legacy = prefs.getString(legacyKey);
  if (legacy != null && storage.read() == null) {
    storage.write(legacy);
  }
  if (legacy != null) await prefs.remove(legacyKey);

  final settings = SettingsStore(prefs);
  final workspace = WorkspaceStore(storage)..ensureDefaultCollections();
  // Converted notes (plain text → blocks) are written back in the new format.
  workspace.flush();
  Attachments.collectGarbage(workspace.referencedAttachments);

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: workspace),
        ChangeNotifierProvider(create: (_) => SyncService()..configure(enabled: settings.iCloudSync)),
        Provider(create: (_) => AuthService()),
      ],
      child: const NotesApp(),
    ),
  );
}
