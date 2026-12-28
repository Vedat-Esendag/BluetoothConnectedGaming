import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_request.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_rules_engine.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_snapshot.dart';
import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';
import 'package:flutter/foundation.dart' show immutable;

/// Wire keys for Pool's payloads. Short by design: every `state` frame carries
/// them, and a BLE link at the unnegotiated MTU moves ~20 bytes per packet.
abstract final class PoolWireKeys {
  /// Flat `[x0, y0, x1, y1, …]` ball positions, indexed by ball id.
  static const String positions = 'b';

  /// Bitmask of pocketed ball ids.
  static const String pocketed = 'p';

  /// Index of the player to shoot (0 = host, 1 = joiner).
  static const String turn = 't';

  /// Index of the winner, or absent while the game is ongoing.
  static const String winner = 'w';

  /// Index of the host's [BallGroup], or absent while the table is open. The
  /// joiner has the other one.
  static const String hostGroup = 'g';

  /// Index of the [PoolFoul] the last shot committed, or absent if it was
  /// clean.
  static const String foul = 'f';

  /// Whether the player to shoot may place the cue ball.
  static const String ballInHand = 'h';

  /// Whether balls are still rolling, so nobody may shoot.
  static const String moving = 'm';

  /// Which [PoolRequest] an `input` payload is.
  static const String kind = 'k';

  /// Where to place the cue ball.
  static const String x = 'x';
  static const String y = 'y';

  /// Shot aim, in radians.
  static const String angle = 'a';

  /// Shot power, 0..1.
  static const String power = 'q';

  /// Where the tip meets the cue ball, each -1..1.
  static const String side = 's';
  static const String height = 'v';
}

/// Number of balls on the table: the cue ball plus fifteen objects.
const int poolBallCount = 16;

/// Decimal places retained for a ball coordinate on the wire.
///
/// The table is 20 units across, so three decimals is well under a pixel at any
/// sane screen size and roughly halves the size of a `state` frame.
const int poolWirePrecision = 3;

/// A decoded, validated authoritative state frame.
@immutable
class PoolNetState {
  const PoolNetState({
    required this.snapshot,
    required this.gameState,
    required this.moving,
  });

  /// Where every ball is.
  final PoolSnapshot snapshot;

  /// Whose turn it is, and whether anyone has won.
  final PoolGameState gameState;

  /// Whether balls are still rolling.
  final bool moving;
}

const String _shotKind = 'shot';
const String _placeKind = 'place';
const String _rematchKind = 'rematch';

/// Encode the host's authoritative state for broadcast (ADR-0003).
Map<String, Object?> encodePoolState(
  PoolSnapshot snapshot,
  PoolGameState gameState, {
  required bool moving,
}) {
  final hostGroup = gameState.groupFor(PoolPlayer.one);
  final positions = <double>[];
  var pocketed = 0;
  for (final ball in snapshot.balls) {
    positions
      ..add(_round(ball.x))
      ..add(_round(ball.y));
    if (ball.pocketed) pocketed |= 1 << ball.id;
  }

  return <String, Object?>{
    PoolWireKeys.positions: positions,
    PoolWireKeys.pocketed: pocketed,
    PoolWireKeys.turn: gameState.currentPlayer.index,
    PoolWireKeys.ballInHand: gameState.ballInHand,
    PoolWireKeys.moving: moving,
    if (gameState.winner != null) PoolWireKeys.winner: gameState.winner!.index,
    if (hostGroup != null) PoolWireKeys.hostGroup: hostGroup.index,
    if (gameState.lastFoul != null)
      PoolWireKeys.foul: gameState.lastFoul!.index,
  };
}

/// Decode a `state` payload, or return null if it is not one.
///
/// The payload has already passed `PeerMessage.fromWire`, which only proves it
/// is a well-formed JSON object — every value here is still the peer's to
/// choose. A client that trusted them would happily render balls at infinity or
/// off the table, so each one is range-checked and a single bad field rejects
/// the whole frame rather than being patched up.
PoolNetState? decodePoolState(Map<String, Object?> payload) {
  final rawPositions = payload[PoolWireKeys.positions];
  if (rawPositions is! List || rawPositions.length != poolBallCount * 2) {
    return null;
  }

  final coordinates = <double>[];
  for (final value in rawPositions) {
    final coordinate = _finiteDouble(value);
    if (coordinate == null) return null;
    coordinates.add(coordinate);
  }

  final pocketedMask = payload[PoolWireKeys.pocketed];
  // Only the low 16 bits can name a real ball.
  if (pocketedMask is! int ||
      pocketedMask < 0 ||
      pocketedMask >= (1 << poolBallCount)) {
    return null;
  }

  final turn = _valueAt(PoolPlayer.values, payload[PoolWireKeys.turn]);
  final ballInHand = payload[PoolWireKeys.ballInHand];
  final moving = payload[PoolWireKeys.moving];
  if (turn == null || ballInHand is! bool || moving is! bool) return null;

  // Absent is meaningful for these three; present but unusable is not.
  final winner = _valueAt(PoolPlayer.values, payload[PoolWireKeys.winner]);
  final hostGroup = _valueAt(BallGroup.values, payload[PoolWireKeys.hostGroup]);
  final foul = _valueAt(PoolFoul.values, payload[PoolWireKeys.foul]);
  if ((winner == null && payload.containsKey(PoolWireKeys.winner)) ||
      (hostGroup == null && payload.containsKey(PoolWireKeys.hostGroup)) ||
      (foul == null && payload.containsKey(PoolWireKeys.foul))) {
    return null;
  }

  final balls = <BallSnapshot>[];
  for (var id = 0; id < poolBallCount; id++) {
    final pocketed = pocketedMask & (1 << id) != 0;
    final x = coordinates[id * 2];
    final y = coordinates[id * 2 + 1];
    // A ball in play must be somewhere on the table. The margin allows for a
    // ball mid-collision with a rail; anything beyond it is not a position the
    // host's simulation could have produced.
    if (!pocketed && !_onTable(x, y)) return null;
    balls.add(BallSnapshot(id: id, x: x, y: y, pocketed: pocketed));
  }

  return PoolNetState(
    snapshot: PoolSnapshot(balls: balls),
    gameState: PoolGameState(
      currentPlayer: turn,
      winner: winner,
      groups: <PoolPlayer, BallGroup>{
        if (hostGroup != null) ...<PoolPlayer, BallGroup>{
          PoolPlayer.one: hostGroup,
          PoolPlayer.two: hostGroup.other,
        },
      },
      lastFoul: foul,
      ballInHand: ballInHand,
      pocketed: <int>{
        for (final ball in balls.skip(1))
          if (ball.pocketed) ball.id,
      },
    ),
    moving: moving,
  );
}

/// Encode a request for the client to send to the host.
Map<String, Object?> encodePoolRequest(PoolRequest request) =>
    switch (request) {
      ShotRequest(:final shot) => <String, Object?>{
        PoolWireKeys.kind: _shotKind,
        PoolWireKeys.angle: _round(shot.angle),
        PoolWireKeys.power: _round(shot.power),
        PoolWireKeys.side: _round(shot.side),
        PoolWireKeys.height: _round(shot.height),
      },
      PlaceCueRequest(:final x, :final y) => <String, Object?>{
        PoolWireKeys.kind: _placeKind,
        PoolWireKeys.x: _round(x),
        PoolWireKeys.y: _round(y),
      },
      RematchRequest() => const <String, Object?>{
        PoolWireKeys.kind: _rematchKind,
      },
    };

/// Decode an `input` payload, or return null if it is not a usable request.
///
/// This proves only that a request is well formed. Whether it is allowed right
/// now — whose turn it is, whether the spot is clear — is for the host's game
/// to decide.
PoolRequest? decodePoolRequest(Map<String, Object?> payload) =>
    switch (payload[PoolWireKeys.kind]) {
      _shotKind => _decodeShot(payload),
      _placeKind => _decodePlacement(payload),
      _rematchKind => const RematchRequest(),
      _ => null,
    };

/// Power and tip position are clamped rather than rejected — a peer sending 1.4 is more likely a
/// rounding artefact than an attack — but a non-finite value is refused
/// outright, because it would propagate straight into the physics world as NaN
/// and corrupt the host's authoritative state for both players.
ShotRequest? _decodeShot(Map<String, Object?> payload) {
  final angle = _finiteDouble(payload[PoolWireKeys.angle]);
  final power = _finiteDouble(payload[PoolWireKeys.power]);
  final side = _finiteDouble(payload[PoolWireKeys.side]);
  final height = _finiteDouble(payload[PoolWireKeys.height]);
  if (angle == null || power == null || side == null || height == null) {
    return null;
  }
  return ShotRequest(
    ShotCommand(
      angle: angle,
      power: power.clamp(0.0, 1.0),
      side: side.clamp(-1.0, 1.0),
      height: height.clamp(-1.0, 1.0),
    ),
  );
}

PlaceCueRequest? _decodePlacement(Map<String, Object?> payload) {
  final x = _finiteDouble(payload[PoolWireKeys.x]);
  final y = _finiteDouble(payload[PoolWireKeys.y]);
  if (x == null || y == null || !_onTable(x, y)) return null;
  return PlaceCueRequest(x, y);
}

bool _onTable(double x, double y) {
  const margin = PoolTable.ballRadius * 2;
  return x.abs() <= PoolTable.halfWidth + margin &&
      y.abs() <= PoolTable.halfHeight + margin;
}

/// The enum value at a peer-supplied index, or null if there is none.
T? _valueAt<T extends Enum>(List<T> values, Object? index) =>
    index is int && index >= 0 && index < values.length ? values[index] : null;

/// JSON numbers decode as `int` or `double`; both are acceptable, NaN and
/// infinity are not.
double? _finiteDouble(Object? value) {
  if (value is! num) return null;
  final asDouble = value.toDouble();
  return asDouble.isFinite ? asDouble : null;
}

double _round(double value) {
  const factor = 1000; // 10^poolWirePrecision
  return (value * factor).roundToDouble() / factor;
}
