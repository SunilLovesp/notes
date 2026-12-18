import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Logs a failure without its message. Error messages can quote the data that failed to
/// parse or save — note text, titles — and device logs are readable by anyone with the phone
/// and a Mac, so only the error's type (and a platform error code) is recorded.
void logError(String what, Object error) {
  final detail = error is PlatformException ? '${error.runtimeType} ${error.code}' : '${error.runtimeType}';
  debugPrint('$what ($detail)');
}
