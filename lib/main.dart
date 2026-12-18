import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/log.dart';
import 'app.dart';
import 'navigation.dart';
import 'services/attachments.dart';
import 'services/reminders.dart';
import 'services/system_integration.dart';
import 'app_providers.dart';
import 'premium/plus.dart';
import 'security/secure_store.dart';
import 'services/backup.dart';
import 'services/native_bridge.dart';
import 'sync/sync_engine.dart';
import 'state/settings_store.dart';
import 'state/version_history.dart';
import 'state/workspace_storage.dart';
import 'state/workspace_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final prefs = await SharedPreferences.getInstance();
  final supportDir = (await getApplicationSupportDirectory()).path;
  await Attachments.init(supportDir);

  // Writing a file by renaming a temp file over it resets its data protection; re-apply it.
  void protect(String path) => NativeBridge.protectFile(path);
  final storage = FileWorkspaceStorage(supportDir, afterWrite: protect);
  // Earlier versions kept the workspace in shared_preferences; move it into the file once.
  const legacyKey = 'workspace.v1';
  final legacy = prefs.getString(legacyKey);
  if (legacy != null && !File('$supportDir/workspace.json').existsSync()) {
    storage.write(legacy);
  }
  if (legacy != null) await prefs.remove(legacyKey);
  // Parsing a large workspace happens off the main thread.
  final parsed = await WorkspaceStore.parseInBackground('$supportDir/workspace.json');

  await Backups.init(supportDir);
  final secure = KeychainStore();
  final settings = SettingsStore(prefs, secure: secure);
  final history = VersionHistory(FileWorkspaceStorage(supportDir, name: 'versions.json', afterWrite: protect));
  final workspace = WorkspaceStore(storage, history: history, preloaded: parsed)..ensureDefaultCollections();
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
    logError('Reminders unavailable', e);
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
  _protectFiles(supportDir);
  if (settings.autoBackup) Backups.autoSnapshot(workspace);

  final plus = PlusStore(prefs, NativeStoreBackend())..refresh();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Roboto'], await rootBundle.loadString('assets/fonts/Roboto_LICENSE.txt'));
  });

  final sync = SyncEngine(store: workspace, transport: CloudKitTransport());
  if (settings.iCloudSync) sync.setEnabled(true);

  // Widgets, the Share extension and Siri share data through the App Group container.
  final groupPath = await NativeBridge.appGroupPath();
  final integration = groupPath == null
      ? null
      : SystemIntegration(
          store: workspace,
          containerPath: groupPath,
          isAppLocked: () => settings.appLockEnabled,
          hideContent: () => !settings.widgetContent,
        );

  runApp(
    MultiProvider(
      providers: appProviders(
        settings: settings,
        workspace: workspace,
        sync: sync,
        secure: secure,
        plus: plus,
        integration: integration,
      ),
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
    logError('Could not apply notification actions', e);
  }
}

/// iOS Data Protection: the workspace, attachments and backups can't be read while the device
/// is locked. Pending notification actions stay readable after first unlock, because the
/// background handler may need to write them while the phone is locked. Temporary shared copies
/// of attachments are removed.
Future<void> _protectFiles(String supportDir) async {
  for (final p in [
    '$supportDir/workspace.json',
    '$supportDir/versions.json',
    '$supportDir/attachments',
    '$supportDir/backups',
  ]) {
    await NativeBridge.protectFile(p);
  }
  await NativeBridge.protectFile('$supportDir/pending_actions', level: 'untilFirstAuth');
  try {
    await for (final e in Directory.systemTemp.list()) {
      if (e is Directory && e.path.split('/').last.startsWith('share-')) await e.delete(recursive: true);
    }
  } catch (_) {}
}
