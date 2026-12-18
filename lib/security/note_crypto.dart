import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// AES-256-GCM encryption for locked notes.
///
/// Payload: base64( version(1) | nonce(12) | ciphertext+tag(16) ). GCM authenticates the data,
/// so a wrong key or tampered payload fails to decrypt instead of producing garbage.
abstract final class NoteCrypto {
  static const _version = 1;
  static final _random = Random.secure();

  static Uint8List newKey() => Uint8List.fromList(List.generate(32, (_) => _random.nextInt(256)));

  static GCMBlockCipher _cipher(bool encrypt, Uint8List key, Uint8List nonce) =>
      GCMBlockCipher(AESEngine())..init(encrypt, AEADParameters(KeyParameter(key), 128, nonce, Uint8List(0)));

  static String encrypt(String plaintext, Uint8List key) {
    final nonce = Uint8List.fromList(List.generate(12, (_) => _random.nextInt(256)));
    final sealed = _cipher(true, key, nonce).process(Uint8List.fromList(utf8.encode(plaintext)));
    return base64Encode([_version, ...nonce, ...sealed]);
  }

  /// Throws if the key is wrong or the data was modified.
  static String decrypt(String payload, Uint8List key) {
    final bytes = base64Decode(payload);
    if (bytes.isEmpty || bytes[0] != _version || bytes.length < 1 + 12 + 16) {
      throw const FormatException('Unsupported locked-note format');
    }
    final nonce = Uint8List.sublistView(bytes, 1, 13);
    final opened = _cipher(false, key, nonce).process(Uint8List.sublistView(bytes, 13));
    return utf8.decode(opened);
  }

  /// Recovery key text: the key in hex, in groups of four (no characters that clash with the
  /// separators, and easy to read aloud or write down).
  static String formatRecoveryKey(Uint8List key) {
    final hex = key.map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
    return [for (var i = 0; i < hex.length; i += 4) hex.substring(i, i + 4)].join('-');
  }

  static Uint8List? parseRecoveryKey(String text) {
    final hex = text.replaceAll(RegExp(r'[\s-]'), '');
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(hex)) return null;
    return Uint8List.fromList([for (var i = 0; i < 64; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]);
  }
}
