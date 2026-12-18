import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'navigation.dart';
import 'services/attachments.dart';
import 'services/auth_service.dart';
import 'services/reminders.dart';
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
  if (workspace.notes.isNotEmpty || workspace.tasks.isNotEmpty) workspace.ensureDefaultCategories();

  // Reminders as local notifications. Tapping one opens its task or note (after launch if
  // needed); "Mark as Done" completes the task.
  String? pendingOpen;
  final reminders = LocalReminderScheduler(
    onOpen: (key) {
      if (!openReminderTarget(key)) pendingOpen = key;
    },
    onComplete: workspace.completeFromNotification,
  )..prefs = settings.notificationPrefs;
  try {
    await reminders.init();
    workspace.reminders = reminders;
    await applyPendingNotificationActions(workspace);
    workspace.resyncReminders();
  } catch (e) {
    debugPrint('Reminders unavailable: $e');
  }
  // Re-schedule everything when notification preferences change.
  var lastPrefs = settings.notificationPrefs;
  settings.addListener(() {
    final p = settings.notificationPrefs;
    if (p.enabled != lastPrefs.enabled || p.sound != lastPrefs.sound || p.snoozeMinutes != lastPrefs.snoozeMinutes) {
      lastPrefs = p;
      reminders.prefs = p;
      workspace.resyncReminders();
    }
  });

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
  if (pendingOpen != null) {
    WidgetsBinding.instance.addPostFrameCallback((_) => openReminderTarget(pendingOpen!));
  }
}

/// Applies "Mark as Done" actions chosen on notifications while the app wasn't running.
Future<void> applyPendingNotificationActions(WorkspaceStore workspace) async {
  try {
    for (final (action, key) in await PendingActions.drain()) {
      if (action == actionDone) workspace.completeFromNotification(key);
    }
  } catch (e) {
    debugPrint('Could not apply notification actions: $e');
  }
}
