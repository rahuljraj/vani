// lib/core/debug_log.dart

import 'package:flutter/foundation.dart' show kDebugMode;

/// Prints while developing, never in a release build. Use it for anything that
/// may hold a name, a number or what the user said: other tools can read the
/// phone's log.
void debugLog(String message) {
  // ignore: avoid_print
  if (kDebugMode) print(message);
}
