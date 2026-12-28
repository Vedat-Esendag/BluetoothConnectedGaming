import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';

/// Something the joiner asks the host to do (ADR-0013).
///
/// A request, not an instruction: the host owns the game (ADR-0003) and refuses
/// anything the rules do not allow at that moment.
sealed class PoolRequest {
  const PoolRequest();
}

/// Strike the cue ball.
class ShotRequest extends PoolRequest {
  const ShotRequest(this.shot);

  final ShotCommand shot;
}

/// Place the cue ball, with ball in hand.
class PlaceCueRequest extends PoolRequest {
  const PlaceCueRequest(this.x, this.y);

  final double x;
  final double y;
}

/// Play again, once a game is over.
class RematchRequest extends PoolRequest {
  const RematchRequest();
}
