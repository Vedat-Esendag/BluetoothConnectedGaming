import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';
import 'package:flutter/foundation.dart' show immutable;

/// Something the joiner asks the host to do (ADR-0013).
///
/// A request, not an instruction: the host owns the game (ADR-0003) and refuses
/// anything the rules do not allow at that moment.
@immutable
sealed class PoolRequest {
  const PoolRequest();
}

/// Strike the cue ball.
class ShotRequest extends PoolRequest {
  const ShotRequest(this.shot);

  final ShotCommand shot;
}

/// Show the host how the shot is being lined up. Changes nothing in the game.
class AimRequest extends PoolRequest {
  const AimRequest(this.shot);

  final ShotCommand shot;

  @override
  bool operator ==(Object other) => other is AimRequest && other.shot == shot;

  @override
  int get hashCode => shot.hashCode;
}

/// Place the cue ball, with ball in hand or for the break.
class PlaceCueRequest extends PoolRequest {
  const PlaceCueRequest(this.x, this.y, {this.isCarrying = false});

  final double x;
  final double y;

  /// Whether the ball is still in hand and will move again. Not sent: it only
  /// means that a later spot may take this one's place.
  final bool isCarrying;

  @override
  bool operator ==(Object other) =>
      other is PlaceCueRequest &&
      other.x == x &&
      other.y == y &&
      other.isCarrying == isCarrying;

  @override
  int get hashCode => Object.hash(x, y, isCarrying);
}

/// Send the table as it is, for a joiner whose screen has only just opened.
class SyncRequest extends PoolRequest {
  const SyncRequest();
}

/// Play again, once a game is over.
class RematchRequest extends PoolRequest {
  const RematchRequest();
}
