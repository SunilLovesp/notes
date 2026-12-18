import '../services/native_bridge.dart';

enum AuthResult { ok, cancelled, failed, passcodeNotSet, lockout, unavailable }

class AuthInfo {
  const AuthInfo({required this.available, required this.biometry, required this.passcodeNotSet});
  final bool available;

  /// faceID, touchID or none.
  final String biometry;
  final bool passcodeNotSet;

  String get methodName => switch (biometry) {
    'faceID' => 'Face ID',
    'touchID' => 'Touch ID',
    _ => 'Passcode',
  };
}

/// Face ID / Touch ID with the device passcode as fallback.
abstract class Authenticator {
  Future<AuthInfo> info();
  Future<AuthResult> authenticate(String reason);
}

class DeviceAuthenticator implements Authenticator {
  @override
  Future<AuthInfo> info() async {
    final r = await NativeBridge.authInfo();
    if (r == null) return const AuthInfo(available: false, biometry: 'none', passcodeNotSet: false);
    return AuthInfo(
      available: r['available'] == true,
      biometry: r['biometry'] as String? ?? 'none',
      passcodeNotSet: r['reason'] == 'passcodeNotSet',
    );
  }

  @override
  Future<AuthResult> authenticate(String reason) async => switch (await NativeBridge.authenticate(reason)) {
    'ok' => AuthResult.ok,
    'cancel' => AuthResult.cancelled,
    'passcodeNotSet' => AuthResult.passcodeNotSet,
    'lockout' => AuthResult.lockout,
    null => AuthResult.unavailable,
    _ => AuthResult.failed,
  };
}

/// For tests.
class FakeAuthenticator implements Authenticator {
  FakeAuthenticator({this.result = AuthResult.ok});
  AuthResult result;
  int calls = 0;

  @override
  Future<AuthInfo> info() async => const AuthInfo(available: true, biometry: 'faceID', passcodeNotSet: false);

  @override
  Future<AuthResult> authenticate(String reason) async {
    calls++;
    return result;
  }
}
