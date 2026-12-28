import 'package:flutter/foundation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Keeps the screen on while two phones depend on each other (ADR-0012).
///
/// A phone that auto-locks suspends the app and the match dies with it, and the
/// player waiting for the other to shoot is exactly the one not touching the
/// screen.
class ScreenAwake {
  const ScreenAwake();

  /// Hold the screen on, or let it sleep again.
  ///
  /// Never throws: failing to hold the screen is no reason to refuse a match.
  Future<void> hold({required bool on}) async {
    try {
      await WakelockPlus.toggle(enable: on);
    } on Object catch (error) {
      debugPrint('ScreenAwake: could not set to $on — $error');
    }
  }
}
