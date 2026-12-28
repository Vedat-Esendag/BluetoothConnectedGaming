import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/games/pool/pool_frame.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_request.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_rules_engine.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_snapshot.dart';
import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';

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

  /// Whether the next shot is the break.
  static const String isBreak = 'i';

  /// Games won, `[host, joiner]`.
  static const String gamesWon = 'n';

  /// The host's clock, in milliseconds.
  static const String clock = 'c';

  /// The host's cue, `[angle, power, side, height, released]`, or absent when
  /// it is not the host's to use.
  static const String cue = 'o';

  /// The hardest hits since the last frame, `[ball, cushion]` in hundredths, or
  /// absent if there were none.
  static const String hits = 'e';

  /// The number of a request, and of the latest one a state frame answers.
  static const String request = 'r';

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

const String _shotKind = 'shot';
const String _aimKind = 'aim';
const String _syncKind = 'sync';
const String _placeKind = 'place';
const String _rematchKind = 'rematch';

/// More than any two people will play in one sitting, and more milliseconds
/// than any match lasts: beyond these a peer is making numbers up.
const int _mostGamesWon = 9999;
const int _latestClock = 1 << 40;
const int _lastRequest = 1 << 31;

/// Encode the host's authoritative state for broadcast (ADR-0003).
Map<String, Object?> encodePoolFrame(PoolFrame frame) {
  final PoolFrame(:snapshot, :gameState, :cue) = frame;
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
    PoolWireKeys.moving: frame.moving,
    PoolWireKeys.isBreak: gameState.isBreak,
    PoolWireKeys.gamesWon: <int>[
      for (final player in PoolPlayer.values) gameState.gamesWonBy(player),
    ],
    PoolWireKeys.request: frame.answered,
    PoolWireKeys.clock: (frame.clock * 1000).round(),
    if (cue != null)
      PoolWireKeys.cue: <Object>[
        _roundAngle(cue.shot.angle),
        _round(cue.shot.power),
        _round(cue.shot.side),
        _round(cue.shot.height),
        cue.released,
      ],
    if (frame.ballHit > 0 || frame.cushionHit > 0)
      PoolWireKeys.hits: <int>[
        (frame.ballHit * 100).round(),
        (frame.cushionHit * 100).round(),
      ],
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
PoolFrame? decodePoolFrame(Map<String, Object?> payload) {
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
  final isBreak = payload[PoolWireKeys.isBreak];
  if (turn == null ||
      ballInHand is! bool ||
      moving is! bool ||
      isBreak is! bool) {
    return null;
  }

  final gamesWon = _twoCounts(payload[PoolWireKeys.gamesWon], _mostGamesWon);
  final hits = payload.containsKey(PoolWireKeys.hits)
      ? _twoCounts(payload[PoolWireKeys.hits], 100)
      : const <int>[0, 0];
  final clock = payload[PoolWireKeys.clock];
  final answered = decodeRequestNumber(payload);
  if (answered == null ||
      gamesWon == null ||
      hits == null ||
      clock is! int ||
      clock < 0 ||
      clock > _latestClock) {
    return null;
  }

  final cue = _decodeCue(payload[PoolWireKeys.cue]);
  if (cue == null && payload.containsKey(PoolWireKeys.cue)) return null;

  // Absent is meaningful for these three; present but unusable is not.
  final winner = _valueAt(PoolPlayer.values, payload[PoolWireKeys.winner]);
  final hostGroup = _valueAt(BallGroup.values, payload[PoolWireKeys.hostGroup]);
  final foul = _valueAt(PoolFoul.values, payload[PoolWireKeys.foul]);
  if ((winner == null && payload.containsKey(PoolWireKeys.winner)) ||
      (hostGroup == null && payload.containsKey(PoolWireKeys.hostGroup)) ||
      (foul == null && payload.containsKey(PoolWireKeys.foul))) {
    return null;
  }

  // The host only has a cue on its own turn, with the table at rest.
  final mayHaveCue = turn == PoolPlayer.one && !moving && winner == null;
  if (cue != null && !mayHaveCue) return null;

  final balls = <BallSnapshot>[];
  for (var id = 0; id < poolBallCount; id++) {
    final pocketed = pocketedMask & (1 << id) != 0;
    final x = coordinates[id * 2];
    final y = coordinates[id * 2 + 1];
    // Every ball must be somewhere on the table, or in a pocket's mouth if it
    // is down. Anything beyond the margin is not a position the host's
    // simulation could have produced.
    if (!_onTable(x, y)) return null;
    balls.add(BallSnapshot(id: id, x: x, y: y, pocketed: pocketed));
  }

  return PoolFrame(
    clock: clock / 1000,
    answered: answered,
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
      isBreak: isBreak,
      gamesWon: <PoolPlayer, int>{
        for (final player in PoolPlayer.values) player: gamesWon[player.index],
      },
    ),
    moving: moving,
    cue: cue,
    ballHit: hits[0] / 100,
    cushionHit: hits[1] / 100,
  );
}

/// The number of the request that a payload makes or answers, or null if it has
/// no usable one.
int? decodeRequestNumber(Map<String, Object?> payload) {
  final number = payload[PoolWireKeys.request];
  return number is int && number >= 0 && number <= _lastRequest ? number : null;
}

/// Two whole numbers from 0 to [most], or null if [value] is anything else.
List<int>? _twoCounts(Object? value, int most) {
  if (value is! List || value.length != 2) return null;
  final counts = value.whereType<int>().toList();
  final areValid =
      counts.length == 2 && counts.every((n) => n >= 0 && n <= most);
  return areValid ? counts : null;
}

PoolCue? _decodeCue(Object? value) {
  if (value is! List || value.length != 5) return null;
  final [angle, power, side, height, released] = value;
  final shot = _shotFrom(angle, power, side, height);
  if (shot == null || released is! bool) return null;
  return PoolCue(shot, released: released);
}

/// Encode a request, numbered [number], for the client to send to the host.
Map<String, Object?> encodePoolRequest(PoolRequest request, int number) =>
    <String, Object?>{
      PoolWireKeys.request: number,
      ..._encodeRequest(request),
    };

Map<String, Object?> _encodeRequest(PoolRequest request) => switch (request) {
  ShotRequest(:final shot) => _encodeShot(_shotKind, shot),
  AimRequest(:final shot) => _encodeShot(_aimKind, shot),
  SyncRequest() => const <String, Object?>{PoolWireKeys.kind: _syncKind},
  PlaceCueRequest(:final x, :final y) => <String, Object?>{
    PoolWireKeys.kind: _placeKind,
    PoolWireKeys.x: _round(x),
    PoolWireKeys.y: _round(y),
  },
  RematchRequest() => const <String, Object?>{
    PoolWireKeys.kind: _rematchKind,
  },
};

Map<String, Object?> _encodeShot(String kind, ShotCommand shot) =>
    <String, Object?>{
      PoolWireKeys.kind: kind,
      PoolWireKeys.angle: _roundAngle(shot.angle),
      PoolWireKeys.power: _round(shot.power),
      PoolWireKeys.side: _round(shot.side),
      PoolWireKeys.height: _round(shot.height),
    };

/// Decode an `input` payload, or return null if it is not a usable request.
///
/// This proves only that a request is well formed. Whether it is allowed right
/// now — whose turn it is, whether the spot is clear — is for the host's game
/// to decide.
PoolRequest? decodePoolRequest(Map<String, Object?> payload) {
  final kind = payload[PoolWireKeys.kind];
  switch (kind) {
    case _shotKind || _aimKind:
      final shot = _shotFrom(
        payload[PoolWireKeys.angle],
        payload[PoolWireKeys.power],
        payload[PoolWireKeys.side],
        payload[PoolWireKeys.height],
      );
      if (shot == null) return null;
      return kind == _shotKind ? ShotRequest(shot) : AimRequest(shot);
    case _placeKind:
      return _decodePlacement(payload);
    case _syncKind:
      return const SyncRequest();
    case _rematchKind:
      return const RematchRequest();
    default:
      return null;
  }
}

/// Power and tip position are clamped rather than rejected — a peer sending 1.4
/// is more likely a rounding artefact than an attack — but a non-finite value is
/// refused outright, because it would propagate straight into the physics world
/// as NaN and corrupt the host's authoritative state for both players. So is an
/// angle beyond a full turn, where a double soon has no precision left.
ShotCommand? _shotFrom(
  Object? rawAngle,
  Object? rawPower,
  Object? rawSide,
  Object? rawHeight,
) {
  final angle = _finiteDouble(rawAngle);
  final power = _finiteDouble(rawPower);
  final side = _finiteDouble(rawSide);
  final height = _finiteDouble(rawHeight);
  if (angle == null || power == null || side == null || height == null) {
    return null;
  }
  if (angle.abs() > 2 * math.pi) return null;
  return ShotCommand(
    angle: angle,
    power: power.clamp(0.0, 1.0),
    side: side.clamp(-1.0, 1.0),
    height: height.clamp(-1.0, 1.0),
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

/// An angle, brought within half a turn either way. A whole table's length away
/// a thousandth of a radian is a pixel, which decides a long pot, so it keeps
/// more places than a position does.
double _roundAngle(double angle) {
  const factor = 100000;
  final turn = math.atan2(math.sin(angle), math.cos(angle));
  return (turn * factor).roundToDouble() / factor;
}

double _round(double value) {
  const factor = 1000; // 10^poolWirePrecision
  return (value * factor).roundToDouble() / factor;
}
