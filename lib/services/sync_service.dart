import 'package:flutter/foundation.dart';

enum SyncStatus { off, idle, syncing, unavailable }

/// iCloud synchronisation status.
///
/// This holds the user's choice and exposes status to the UI. The actual CloudKit transport
/// is not implemented yet: it needs the iCloud capability on the Runner target plus a native
/// CloudKit bridge (or a plugin) that pushes and pulls the workspace JSON.
class SyncService extends ChangeNotifier {
  SyncStatus status = SyncStatus.off;
  DateTime? lastSynced;

  void configure({required bool enabled}) {
    final next = enabled ? SyncStatus.idle : SyncStatus.off;
    if (next != status) {
      status = next;
      notifyListeners();
    }
  }

  String get label => switch (status) {
    SyncStatus.off => 'Off',
    SyncStatus.idle => 'On',
    SyncStatus.syncing => 'Syncing…',
    SyncStatus.unavailable => 'Unavailable',
  };
}
