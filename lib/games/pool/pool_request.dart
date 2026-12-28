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

/// Show the host how the shot is being lined up. Changes nothing in the game.
class AimRequest extends PoolRequest {
  const AimRequest(this.shot);

  final ShotCommand shot;
}

/// Place the cue ball, with ball in hand or for the break.
class PlaceCueRequest extends PoolRequest {
  const PlaceCueRequest(this.x, this.y);

  final double x;
  final double y;
}

/// Send the table as it is, for a joiner whose screen has only just opened.
class SyncRequest extends PoolRequest {
  const SyncRequest();
}

/// Play again, once a game is over.
class RematchRequest extends PoolRequest {
  const RematchRequest();
}
