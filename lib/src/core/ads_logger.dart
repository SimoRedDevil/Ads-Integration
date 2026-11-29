import 'package:flutter/foundation.dart';

/// Prints package diagnostics when enabled.
class AdsLogger {
  AdsLogger({this.enabled = false});

  bool enabled;

  void call(String message) {
    if (enabled) debugPrint('[ads_integration] $message');
  }
}
