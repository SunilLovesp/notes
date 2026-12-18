import 'package:flutter/foundation.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

class AppleSignInResult {
  const AppleSignInResult({required this.userId, this.name, this.email});
  final String userId;
  final String? name;
  final String? email;
}

class AuthException implements Exception {
  const AuthException(this.message, {this.cancelled = false});
  final String message;
  final bool cancelled;
  @override
  String toString() => message;
}

/// Wraps Sign in with Apple.
///
/// Requires the "Sign In with Apple" capability on the Runner target in Xcode
/// (see README). Without it Apple returns an authorisation error that is surfaced to the user.
class AuthService {
  Future<bool> get isAvailable async {
    if (kIsWeb) return false;
    try {
      return await SignInWithApple.isAvailable();
    } catch (_) {
      return false;
    }
  }

  Future<AppleSignInResult> signInWithApple() async {
    try {
      final cred = await SignInWithApple.getAppleIDCredential(
        scopes: [AppleIDAuthorizationScopes.fullName, AppleIDAuthorizationScopes.email],
      );
      final name = [cred.givenName, cred.familyName].whereType<String>().join(' ').trim();
      return AppleSignInResult(userId: cred.userIdentifier ?? '', name: name.isEmpty ? null : name, email: cred.email);
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) {
        throw const AuthException('Sign in was cancelled.', cancelled: true);
      }
      throw AuthException('Apple sign in failed (${e.code.name}). ${e.message}');
    } catch (e) {
      throw AuthException('Sign in with Apple is not available on this device. ($e)');
    }
  }
}
