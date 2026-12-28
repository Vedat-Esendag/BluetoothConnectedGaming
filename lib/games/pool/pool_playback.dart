import 'dart:collection';
import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/games/pool/pool_frame.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_snapshot.dart';

/// Plays the host's frames back smoothly on the other phone.
///
/// Frames arrive over the air unevenly and far less often than the screen
/// refreshes. Showing the table slightly in the past leaves time for the next
/// frame to arrive, so that balls can be drawn travelling evenly from one to
/// the other. A frame's news, such as whose turn it is, is held back until its
/// moment comes up, so it always agrees with the picture.
class PoolPlayback {
  /// How far behind the newest frame to play, in seconds: long enough for two
  /// more to be on their way.
  static const double _delay = 0.07;

  /// How far behind to start after a silence. Less, so that a shot is seen
  /// sooner; playback then runs slow until it is [_delay] behind.
  static const double _openingDelay = 0.04;

  /// The most time a pair of frames is taken to span. The host goes quiet while
  /// nothing happens, and that wait is not to be played back.
  static const double _longestGap = 0.1;

  /// How far playback may stray from [_delay] before it skips instead of
  /// changing pace.
  static const double _tolerance = 0.12;

  /// More frames than ever wait while the game is on screen. Nothing plays them
  /// while the app is in the background, and the host must not fill the memory.
  static const int mostWaiting = 60;

  final Queue<PoolFrame> _waiting = Queue<PoolFrame>();
  PoolFrame? _last;
  double _now = 0;

  /// Take a frame from the host.
  void add(PoolFrame frame) {
    final newest = _waiting.isEmpty ? _last : _waiting.last;
    if (newest == null || frame.clock - newest.clock > _longestGap) {
      // The first news after a silence.
      _now = frame.clock - _openingDelay;
    } else if (frame.clock < newest.clock) {
      // Only a host that started over does this.
      _waiting.clear();
      _last = null;
      _now = frame.clock;
    }
    _waiting.add(frame);
    if (_waiting.length > mostWaiting) _waiting.removeFirst();
  }

  /// Move on by [dt] seconds, and return the frames whose moment has come.
  List<PoolFrame> advance(double dt) {
    if (_waiting.isEmpty) return const <PoolFrame>[];
    final behind = _waiting.last.clock - _delay - _now;
    // A little faster or slower is invisible, and absorbs an uneven link.
    _now += behind.abs() > _tolerance
        ? behind + dt
        : dt * (1 + (behind * 2).clamp(-0.2, 0.2));
    final due = <PoolFrame>[];
    while (_waiting.isNotEmpty && _waiting.first.clock <= _now) {
      due.add(_last = _waiting.removeFirst());
    }
    return due;
  }

  /// The table now: [shown], moved towards the next frame if one is waiting.
  PoolSnapshot between(PoolSnapshot shown) {
    if (_waiting.isEmpty) return shown;
    final next = _waiting.first;
    // Balls that were put somewhere, rather than rolled, do not glide there.
    if (!next.moving && !(_last?.moving ?? false)) return shown;
    final start = math.max(
      _last?.clock ?? 0,
      next.clock - _longestGap,
    );
    final span = next.clock - start;
    if (span <= 0) return shown;
    return shown.towards(next.snapshot, ((_now - start) / span).clamp(0, 1));
  }
}
