import 'dart:convert';
import 'dart:typed_data';

import '../models/models.dart';
import '../state/workspace_store.dart';
import 'authenticator.dart';
import 'note_crypto.dart';
import 'secure_store.dart';

/// Locking individual notes: AES-256-GCM encryption of the note's content with a key kept in the
/// iOS Keychain on this device. Opening a locked note requires Face ID / Touch ID or the passcode.
///
/// This is device-level protection. It is not end-to-end encryption: the key never leaves this
/// device (unless you copy the recovery key), so other devices can open locked notes only after
/// you enter the recovery key there.
class NoteLockService {
  NoteLockService({required this.secure, required this.auth});

  final SecureStore secure;
  final Authenticator auth;
  static const _keyName = 'note-key-v1';

  Future<Uint8List?> _key() async {
    final v = await secure.read(_keyName);
    return v == null ? null : base64Decode(v);
  }

  Future<Uint8List> _ensureKey() async {
    final existing = await _key();
    if (existing != null) return existing;
    final key = NoteCrypto.newKey();
    await secure.write(_keyName, base64Encode(key));
    return key;
  }

  Future<bool> hasKey() async => await _key() != null;

  Future<String?> _verify(String reason) async {
    final r = await auth.authenticate(reason);
    return switch (r) {
      AuthResult.ok => null,
      AuthResult.cancelled => '',
      AuthResult.passcodeNotSet => 'Set a passcode for this iPhone to use locked notes.',
      AuthResult.unavailable => 'Face ID and passcode aren\'t available here.',
      AuthResult.lockout => 'Too many attempts. Unlock your iPhone with its passcode first.',
      AuthResult.failed => 'Couldn\'t verify.',
    };
  }

  /// Returns null on success, '' if cancelled, or a message.
  Future<String?> lock(WorkspaceStore store, Note n, {bool keepOpen = false}) async {
    final err = await _verify('Lock "${n.displayTitle}"');
    if (err != null) return err;
    store.lockNote(n, await _ensureKey(), keepOpen: keepOpen);
    return null;
  }

  /// Decrypts a locked note for this session. Returns null on success, '' if cancelled, or a message.
  Future<String?> open(WorkspaceStore store, Note n) async {
    if (!n.locked || store.isUnsealed(n)) return null;
    final err = await _verify('Open "${n.displayTitle}"');
    if (err != null) return err;
    final key = await _key();
    if (key == null || !store.unsealNote(n, key)) {
      return 'This note was locked on another device. Enter your recovery key in Settings › Face ID & Privacy to open it here.';
    }
    return null;
  }

  Future<String?> removeLock(WorkspaceStore store, Note n) async {
    final err = await open(store, n);
    if (err != null) return err;
    store.removeLock(n);
    return null;
  }

  /// The recovery key (after verifying the owner), or an error/'' if cancelled.
  Future<({String? key, String? error})> recoveryKey() async {
    final err = await _verify('Show your recovery key');
    if (err != null) return (key: null, error: err);
    return (key: NoteCrypto.formatRecoveryKey(await _ensureKey()), error: null);
  }

  /// Installs a recovery key on this device. Fails if it can't open existing locked notes.
  Future<String?> importRecoveryKey(WorkspaceStore store, String text) async {
    final key = NoteCrypto.parseRecoveryKey(text);
    if (key == null) return 'That doesn\'t look like a recovery key.';
    if (!store.keyOpensLockedNotes(key)) return 'This key doesn\'t open the locked notes here.';
    await secure.write(_keyName, base64Encode(key));
    return null;
  }
}
