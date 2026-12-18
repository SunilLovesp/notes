import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Native iOS features: document scanning, Quick Look previews and thumbnails, the share
/// sheet and audio recording (see `NativeBridge` in ios/Runner/AppDelegate.swift).
///
/// Every call fails soft (returns null/false) where the native side isn't available, such as
/// in tests or on other platforms.
abstract final class NativeBridge {
  static const _channel = MethodChannel('notes/native');

  static bool get isIOS => !kIsWeb && Platform.isIOS;

  static Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    }
  }

  /// Opens the document camera. Returns the path of a PDF of the scanned pages, or null if
  /// cancelled. Throws a [PlatformException] with code `unsupported` where scanning isn't available.
  static Future<({String path, int pages})?> scanDocument() async {
    final r = await _call<Map<Object?, Object?>>('scanDocument');
    if (r == null) return null;
    return (path: r['path'] as String, pages: r['pages'] as int? ?? 1);
  }

  /// Shows a file in Quick Look. Returns false if it couldn't be shown.
  static Future<bool> previewFile(String path, {String? title}) async =>
      await _call<bool>('previewFile', {'path': path, 'title': title}) ?? false;

  /// Renders a thumbnail of a file to [out] (PNG). Returns [out], or null if none could be made.
  static Future<String?> thumbnail(String path, String out, {double width = 300, double height = 400}) =>
      _call<String>('thumbnail', {'path': path, 'out': out, 'width': width, 'height': height});

  /// Opens the share sheet. Returns whether the user completed a share.
  static Future<bool> share({List<String> paths = const [], String? text}) async =>
      await _call<bool>('share', {'paths': paths, 'text': text}) ?? false;

  /// Starts recording to [path] (m4a). Throws a [PlatformException] with code `denied` when the
  /// microphone isn't allowed.
  static Future<bool> startRecording(String path) async => await _call<bool>('startRecording', {'path': path}) ?? false;

  /// Elapsed seconds and input level (0–1) while recording.
  static Future<({double seconds, double level})?> recordingStatus() async {
    final r = await _call<Map<Object?, Object?>>('recordingStatus');
    if (r == null) return null;
    return (seconds: (r['seconds'] as num).toDouble(), level: (r['level'] as num).toDouble());
  }

  /// Stops recording; returns the recording's length in seconds.
  static Future<double?> stopRecording() async => (await _call<num>('stopRecording'))?.toDouble();

  static Future<void> cancelRecording() => _call<bool>('cancelRecording');

  // ---------- Security ----------

  static Future<Map<Object?, Object?>?> authInfo() => _call<Map<Object?, Object?>>('authInfo');

  /// "ok", "cancel", "failed", "passcodeNotSet", "lockout"; null where unavailable.
  static Future<String?> authenticate(String reason) => _call<String>('authenticate', {'reason': reason});

  static Future<String?> keychainGet(String key) => _call<String>('keychainGet', {'key': key});
  static Future<bool> keychainSet(String key, String value) async =>
      await _call<bool>('keychainSet', {'key': key, 'value': value}) ?? false;
  static Future<bool> keychainDelete(String key) async => await _call<bool>('keychainDelete', {'key': key}) ?? false;

  /// iOS Data Protection: "complete" or "untilFirstAuth".
  static Future<bool> protectFile(String path, {String level = 'complete'}) async =>
      await _call<bool>('protectFile', {'path': path, 'level': level}) ?? false;

  // ---------- CloudKit ----------

  static Future<String?> cloudStatus() => _call<String>('cloudStatus');
  static Future<Map<Object?, Object?>?> cloudFetch(String? token) =>
      _call<Map<Object?, Object?>>('cloudFetch', {'token': token});
  static Future<Map<Object?, Object?>?> cloudSave(List<Map<String, Object?>> records, List<String> deletes) =>
      _call<Map<Object?, Object?>>('cloudSave', {'records': records, 'deletes': deletes});

  // ---------- App icons & StoreKit ----------

  /// Null restores the default icon. Returns whether it changed.
  static Future<bool> setAppIcon(String? name) async => await _call<bool>('setAppIcon', {'name': name}) ?? false;
  static Future<String?> currentAppIcon() => _call<String>('currentAppIcon');

  static Future<List?> storeProducts(List<String> ids) => _call<List>('storeProducts', {'ids': ids});
  static Future<String?> storePurchase(String id) => _call<String>('storePurchase', {'id': id});
  static Future<List?> storeEntitlements() => _call<List>('storeEntitlements');
  static Future<List?> storeRestore() => _call<List>('storeRestore');

  static final _handlers = <String, void Function(Object? arguments)>{};

  /// Handles a call from the iOS side (one handler per method).
  static void on(String method, void Function(Object? arguments) handler) {
    _handlers[method] = handler;
    _channel.setMethodCallHandler((call) async => _handlers[call.method]?.call(call.arguments));
  }

  /// Called when StoreKit reports a change (purchase elsewhere, refund, renewal).
  static set onEntitlementsChanged(VoidCallback callback) => on('entitlementsChanged', (_) => callback());

  // ---------- Widgets, Share extension, Siri & Shortcuts ----------

  /// The App Group container shared with the widgets and extensions, or null if unavailable.
  static Future<String?> appGroupPath() => _call<String>('appGroupPath');

  static Future<void> reloadWidgets() => _call<void>('reloadWidgets');

  /// Tells iOS the app can handle links now; returns links that arrived before (cold launch).
  static Future<List<String>> linksReady() async => ((await _call<List>('linksReady')) ?? const []).cast<String>();
}
