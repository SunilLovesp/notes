import '../services/native_bridge.dart';

/// Small secrets (encryption key, Apple account id) kept in the iOS Keychain — stored only on
/// this device and readable only while it's unlocked.
abstract class SecureStore {
  Future<String?> read(String key);
  Future<bool> write(String key, String value);
  Future<bool> delete(String key);
}

class KeychainStore implements SecureStore {
  @override
  Future<String?> read(String key) => NativeBridge.keychainGet(key);
  @override
  Future<bool> write(String key, String value) => NativeBridge.keychainSet(key, value);
  @override
  Future<bool> delete(String key) => NativeBridge.keychainDelete(key);
}

class MemorySecureStore implements SecureStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<bool> write(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> delete(String key) async => values.remove(key) != null || true;
}
