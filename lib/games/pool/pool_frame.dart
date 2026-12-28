import 'package:bluetooth_connected_gaming/games/pool/pool_rules_engine.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_snapshot.dart';
import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';
import 'package:flutter/foundation.dart' show immutable;

/// The cue as the player holding it has it.
@immutable
class PoolCue {
  const PoolCue(this.shot, {this.released = false});

  /// Where it points, how far it is drawn back and where it will strike.
  final ShotCommand shot;

  /// Whether it has been let go and is on its way to the ball.
  final bool released;

  @override
  bool operator ==(Object other) =>
      other is PoolCue && other.shot == shot && other.released == released;

  @override
  int get hashCode => Object.hash(shot, released);
}

/// Everything the host tells the other phone about one moment (ADR-0003).
@immutable
class PoolFrame {
  const PoolFrame({
    required this.clock,
    required this.snapshot,
    required this.gameState,
    required this.moving,
    this.answered = 0,
    this.cue,
    this.ballHit = 0,
    this.cushionHit = 0,
  });

  /// When this was, in seconds of the host's own time. Lets the other phone
  /// play frames back evenly however unevenly they arrive.
  final double clock;

  /// Where every ball is.
  final PoolSnapshot snapshot;

  /// Whose turn it is, and whether anyone has won.
  final PoolGameState gameState;

  /// Whether balls are still rolling, so nobody may shoot.
  final bool moving;

  /// The number of the joiner's latest request that this frame takes into
  /// account. Until it reaches a request, the frame says nothing about it.
  final int answered;

  /// The host's cue, while it is the host's turn to use it.
  final PoolCue? cue;

  /// The hardest that balls, and a ball and a cushion, have met since the last
  /// frame, from 0 to 1.
  final double ballHit;
  final double cushionHit;
}
