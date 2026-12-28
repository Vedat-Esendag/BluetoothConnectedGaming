import 'dart:async';
import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/games/pool/pool_sounds.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_table_event.dart';
import 'package:flutter/services.dart';

/// Turns what happens on the table into sound and touch.
///
/// Fifteen balls breaking apart would be fifteen clicks in one frame, which is
/// a crackle and not a break. So sounds of one kind keep a short distance, and
/// only a much louder one may cut in.
class PoolFeedback {
  PoolFeedback({PoolSounds? sounds, DateTime Function() now = DateTime.now})
    : _sounds = sounds,
      _now = now;

  /// A hit this strong sounds like a break rather than a click.
  static const double _hard = 0.6;

  /// Weaker touches than this are silent, as they are across a room.
  static const double _faintest = 0.02;

  static const double _muchLouder = 1.6;

  static const Duration _soundGap = Duration(milliseconds: 28);
  static const Duration _hapticGap = Duration(milliseconds: 90);

  final DateTime Function() _now;
  final Map<PoolTableEventKind, (DateTime, double)> _last =
      <PoolTableEventKind, (DateTime, double)>{};
  PoolSounds? _sounds;
  DateTime? _lastHaptic;
  bool _isDisposed = false;

  /// Reads the sounds in. Until that is done, and if it fails, there is only
  /// touch.
  Future<void> load() async {
    final sounds = await PoolSounds.load();
    if (_isDisposed) return sounds?.dispose();
    _sounds = sounds;
  }

  /// Lets the player hear and feel [event].
  void play(PoolTableEvent event) {
    final strength = event.strength.clamp(0.0, 1.0);
    if (strength < _faintest || _isCrowded(event.kind, strength)) return;
    // Loudness follows the square root, so soft shots are still heard.
    _sounds?.play(
      switch (event.kind) {
        PoolTableEventKind.cueStrike => PoolSound.cue,
        PoolTableEventKind.ballHit =>
          strength < _hard ? PoolSound.click : PoolSound.crack,
        PoolTableEventKind.cushionHit => PoolSound.cushion,
        PoolTableEventKind.ballDrop => PoolSound.drop,
      },
      volume: math.sqrt(strength),
    );
    _touch(event.kind, strength);
  }

  /// Tells a player who may have looked away that the table is theirs.
  void yourTurn() => unawaited(HapticFeedback.lightImpact());

  bool _isCrowded(PoolTableEventKind kind, double strength) {
    final now = _now();
    if (_last[kind] case (
      final at,
      final louder,
    ) when now.difference(at) < _soundGap && strength < louder * _muchLouder) {
      return true;
    }
    _last[kind] = (now, strength);
    return false;
  }

  void _touch(PoolTableEventKind kind, double strength) {
    final haptic = switch (kind) {
      PoolTableEventKind.cueStrike when strength > _hard =>
        HapticFeedback.heavyImpact,
      PoolTableEventKind.cueStrike => HapticFeedback.mediumImpact,
      PoolTableEventKind.ballDrop => HapticFeedback.mediumImpact,
      PoolTableEventKind.ballHit when strength > 0.35 =>
        HapticFeedback.lightImpact,
      _ => null,
    };
    if (haptic == null) return;
    final now = _now();
    // A ball dropping is what the shot was for, so it is always felt.
    if (kind != PoolTableEventKind.ballDrop) {
      final last = _lastHaptic;
      if (last != null && now.difference(last) < _hapticGap) return;
    }
    _lastHaptic = now;
    unawaited(haptic());
  }

  /// Stops the sounds and lets go of the speaker.
  void dispose() {
    _isDisposed = true;
    _sounds?.dispose();
    _sounds = null;
  }
}
