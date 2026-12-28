import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_snapshot.dart';
import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';
import 'package:forge2d/forge2d.dart';

/// The headless, deterministic Pool physics core (ADR-0008).
///
/// Owns a top-down (gravity-free) forge2d world: a cue ball, fifteen object
/// balls, four rails and six pockets. [step] advances one fixed timestep and
/// returns an authoritative [PoolSnapshot]. It imports `forge2d` only — never
/// Flame — and is **role-agnostic**: it knows nothing of `GameSession`, host vs
/// client, or the transport. The caller drives it.
class PoolSimulation {
  PoolSimulation() {
    _rackBalls();
    _buildRails();
    _world.setContactListener(_contacts);
  }

  /// The fixed physics timestep. Public so the game loop steps at the exact
  /// rate the simulation was tuned for (one source of truth).
  static const double fixedDt = 1 / 60;

  /// Physics runs finer than [fixedDt] so that a break shot, which crosses
  /// several balls' width in one step, still meets the rack accurately.
  static const int _substeps = 4;
  static const double _substepDt = fixedDt / _substeps;

  /// Cue ball speed at full power: a hard break, about 9 m/s at this scale.
  static const double _maxSpeed = 90;

  /// How far off centre the tip can strike, in ball radii, before it would
  /// slip off a real ball.
  static const double _miscueLimit = 0.5;

  /// Deceleration while a ball skids on the cloth, and while it rolls. The
  /// first is a real table's; the second is a slowish one's, so that turns do
  /// not drag.
  static const double _slidingFriction = 20;
  static const double _rollingFriction = 2.2;

  static const double _ballRestitution = 0.95;
  static const double _railRestitution = 0.82;

  /// How much of a ball's roll a cushion turns around with it.
  static const double _railRollReturned = 0.45;

  static const double _railThickness = 1;

  static const int _ballCategory = 0x0002;
  static const int _railCategory = 0x0004;

  /// Ball ids in rack order, apex first, filling each row in turn. The 8 is in
  /// the middle and the back corners hold one ball of each group.
  static const List<int> _rackOrder = <int>[
    ...<int>[1],
    ...<int>[9, 2],
    ...<int>[10, 8, 3],
    ...<int>[4, 14, 7, 11],
    ...<int>[12, 6, 15, 13, 5],
  ];

  final World _world = World(Vector2.zero());
  final List<_Ball> _balls = <_Ball>[];
  final _FirstContactListener _contacts = _FirstContactListener();

  /// Advances the world by one fixed step, applying any [commands] first, and
  /// returns the resulting snapshot. Pure function of (current state, commands).
  PoolSnapshot step([List<ShotCommand> commands = const <ShotCommand>[]]) {
    commands.forEach(_applyShot);
    for (var i = 0; i < _substeps; i++) {
      _applyClothFriction();
      _world.stepDt(_substepDt);
      _turnRollAtRails();
      _pocketBalls();
    }
    return snapshot();
  }

  /// The id of the first ball the cue ball touched since [beginShot], or null
  /// if it has not touched one.
  ///
  /// 8-ball's legality rules turn on what you hit *first*, which is a physics
  /// fact the rules engine cannot recompute from positions — so the world
  /// records it as it happens.
  int? get firstBallStruck => _contacts.firstStruck;

  /// Whether any ball has touched a rail since the cue ball's first contact.
  ///
  /// The other half of a legal shot: pot nothing and drive nothing to a
  /// cushion, and it is a foul even if you hit the right ball. A cushion the
  /// cue ball touched on its way to that ball does not count.
  bool get railContacted => _contacts.railTouched;

  /// Reset per-shot contact tracking. Call immediately before applying a shot.
  void beginShot() => _contacts.reset();

  /// The current authoritative state of every ball.
  PoolSnapshot snapshot() => PoolSnapshot(
    balls: <BallSnapshot>[
      for (final ball in _balls)
        BallSnapshot(
          id: ball.id,
          x: ball.pocketed ? 0 : ball.body.position.x,
          y: ball.pocketed ? 0 : ball.body.position.y,
          pocketed: ball.pocketed,
        ),
    ],
  );

  /// Whether every ball in play has effectively stopped moving.
  bool get isAtRest => _balls.every(
    (ball) =>
        ball.pocketed ||
        (ball.body.linearVelocity.length2 == 0 && ball.roll.length2 == 0),
  );

  void _applyShot(ShotCommand command) {
    final cue = _balls.first;
    if (cue.pocketed) return;
    final speed = command.power.clamp(0.0, 1.0) * _maxSpeed;
    final direction = Vector2(math.cos(command.angle), math.sin(command.angle));
    // Striking a solid sphere off centre spins it at 5/2 · speed · offset.
    double spin(double offset) =>
        2.5 * speed * offset.clamp(-1.0, 1.0) * _miscueLimit;

    cue
      ..roll = direction * spin(command.height)
      ..body.linearVelocity = direction * speed
      ..body.angularVelocity = spin(command.side) / PoolTable.ballRadius;
  }

  /// Slows every ball the way cloth does, for one substep.
  ///
  /// A struck ball skids first: friction drags its speed and its roll together
  /// until they match, and only then does it roll, losing speed far more
  /// slowly. This is what makes follow, draw and stop shots work, because a
  /// collision changes a ball's speed but not its roll.
  void _applyClothFriction() {
    const slowing = _slidingFriction * _substepDt;
    for (final ball in _balls) {
      if (ball.pocketed) continue;
      final velocity = ball.body.linearVelocity.clone();
      final slip = velocity - ball.roll;
      final slipSpeed = slip.length;
      if (slipSpeed > slowing * 3.5) {
        final along = slip / slipSpeed;
        ball
          ..roll = ball.roll + along * (slowing * 2.5)
          ..body.linearVelocity = velocity - along * slowing;
        continue;
      }
      final rolling = velocity - slip * (2 / 7);
      final speed = rolling.length;
      const loss = _rollingFriction * _substepDt;
      final slowed = speed <= loss
          ? Vector2.zero()
          : rolling * ((speed - loss) / speed);
      ball
        ..roll = slowed
        ..body.linearVelocity = slowed;
    }
  }

  /// A cushion reverses a ball's travel but only part of its roll.
  void _turnRollAtRails() {
    for (final (id, rail) in _contacts.takeRailHits()) {
      final ball = _balls[id];
      final roll = ball.roll;
      ball.roll = rail.isEnd
          ? Vector2(-roll.x * _railRollReturned, roll.y)
          : Vector2(roll.x, -roll.y * _railRollReturned);
    }
  }

  void _pocketBalls() {
    for (final ball in _balls) {
      if (ball.pocketed) continue;
      final position = ball.body.position;
      if (!PoolTable.isPocketed(position.x, position.y)) continue;
      ball.pocketed = true;
      _world.destroyBody(ball.body);
    }
  }

  /// Returns a scratched cue ball to the head spot, or to the nearest clear
  /// spot if another ball is sitting there. No-op if it is already in play.
  void respawnCue() {
    if (!_balls.first.pocketed) return;
    _spotBall(0, PoolTable.headSpot);
  }

  /// Returns a pocketed 8-ball to the foot spot, or as near behind it as fits.
  /// No-op if it is already in play.
  void respotEight() {
    if (!_balls[8].pocketed) return;
    _spotBall(8, PoolTable.footSpot);
  }

  /// Puts the cue ball at ([x], [y]) and returns whether that was possible.
  ///
  /// Refused, changing nothing, unless the spot is on the cloth and clear of
  /// every ball and pocket.
  bool placeCue(double x, double y) {
    if (!PoolTable.isClear(snapshot(), x, y, ignoring: 0)) return false;
    _putBall(0, x, y);
    return true;
  }

  void _spotBall(int id, (double, double) spot) {
    final table = snapshot();
    final (x, y) = _spotsNear(spot).firstWhere(
      (at) => PoolTable.isClear(table, at.$1, at.$2, ignoring: id),
    );
    _putBall(id, x, y);
  }

  /// Every candidate spot in order of preference: along the long line through
  /// [spot], first towards the foot rail and then back towards the head rail,
  /// then the same along lines ever further to either side. Fifteen balls can
  /// block one line but not the whole table, so one is always clear.
  static Iterable<(double, double)> _spotsNear((double, double) spot) sync* {
    const stride = 0.05;
    final (startX, startY) = spot;
    for (var side = 0.0; side < PoolTable.halfHeight; side += stride) {
      for (final y in <double>{startY + side, startY - side}) {
        for (var x = startX; x < PoolTable.halfWidth; x += stride) {
          yield (x, y);
        }
        for (var x = startX; x > -PoolTable.halfWidth; x -= stride) {
          yield (x, y);
        }
      }
    }
  }

  void _putBall(int id, double x, double y) {
    final ball = _balls[id];
    if (!ball.pocketed) _world.destroyBody(ball.body);
    ball
      ..body = _createBallBody(id, Vector2(x, y))
      ..roll = Vector2.zero()
      ..pocketed = false;
  }

  void _rackBalls() {
    final spots = <int, Vector2>{0: _vector(PoolTable.headSpot)};
    const spacing = PoolTable.ballRadius * 2 + 0.004;
    final (apexX, _) = PoolTable.footSpot;
    var slot = 0;
    for (var row = 0; row < 5; row++) {
      final x = apexX + row * spacing * 0.8661; // cos(30°) row offset
      for (var i = 0; i <= row; i++) {
        spots[_rackOrder[slot++]] = Vector2(x, (i - row / 2) * spacing);
      }
    }
    // Added in id order: a ball's index in [_balls] and in every snapshot is
    // its id.
    for (var id = 0; id < spots.length; id++) {
      _balls.add(_Ball(id, _createBallBody(id, spots[id]!)));
    }
  }

  static Vector2 _vector((double, double) spot) => Vector2(spot.$1, spot.$2);

  /// A ball is two coincident fixtures because forge2d gives a contact the
  /// *higher* restitution of its two sides: with one, a cushion could never be
  /// less bouncy than a ball. The first meets balls, the second meets rails.
  Body _createBallBody(int id, Vector2 position) {
    final shape = CircleShape()..radius = PoolTable.ballRadius;
    return _world.createBody(
        BodyDef()
          ..type = BodyType.dynamic
          ..position = position
          ..angularDamping = 0.8
          ..bullet = true, // continuous collision: don't tunnel through rails
      )
      ..userData = _BallTag(id)
      ..createFixture(
        FixtureDef(
          shape,
          friction: 0.2,
          restitution: _ballRestitution,
          filter: Filter()
            ..categoryBits = _ballCategory
            ..maskBits = _ballCategory,
        ),
      )
      ..createFixture(
        FixtureDef(
          shape,
          density: 0, // the first fixture already carries the ball's mass
          friction: 0.2,
          filter: Filter()
            ..categoryBits = _ballCategory
            ..maskBits = _railCategory,
        ),
      );
  }

  void _buildRails() {
    const t = _railThickness;
    const halfWidth = PoolTable.halfWidth;
    const halfHeight = PoolTable.halfHeight;
    _addRail(
      Vector2(0, -halfHeight - t / 2),
      halfWidth + t,
      t / 2,
      isEnd: false,
    );
    _addRail(
      Vector2(0, halfHeight + t / 2),
      halfWidth + t,
      t / 2,
      isEnd: false,
    );
    _addRail(
      Vector2(-halfWidth - t / 2, 0),
      t / 2,
      halfHeight + t,
      isEnd: true,
    );
    _addRail(Vector2(halfWidth + t / 2, 0), t / 2, halfHeight + t, isEnd: true);
  }

  void _addRail(
    Vector2 center,
    double halfW,
    double halfH, {
    required bool isEnd,
  }) {
    _world.createBody(BodyDef()..position = center)
      ..userData = _RailTag(isEnd: isEnd)
      ..createFixture(
        FixtureDef(
          PolygonShape()..setAsBoxXY(halfW, halfH),
          friction: 0.2,
          restitution: _railRestitution,
          filter: Filter()
            ..categoryBits = _railCategory
            ..maskBits = _ballCategory,
        ),
      );
  }
}

class _Ball {
  _Ball(this.id, this.body);

  final int id;
  Body body;

  /// The velocity this ball's roll alone would carry it at. Equal to its actual
  /// velocity once it has stopped skidding.
  Vector2 roll = Vector2.zero();

  bool pocketed = false;
}

/// Marks a body as ball [id], so contacts can be attributed.
class _BallTag {
  const _BallTag(this.id);

  final int id;
}

/// Marks a body as a cushion, across the table's end or along its side.
class _RailTag {
  const _RailTag({required this.isEnd});

  final bool isEnd;
}

/// Records the two physics facts 8-ball's foul rules need: what the cue ball
/// touched first, and whether anything reached a cushion after that.
///
/// Contacts are the only place these can be observed — by the time the table is
/// at rest, the information is gone.
class _FirstContactListener extends ContactListener {
  int? firstStruck;
  bool railTouched = false;
  final List<(int, _RailTag)> _railHits = <(int, _RailTag)>[];

  /// Every ball that has met a cushion since the last call.
  List<(int, _RailTag)> takeRailHits() {
    final hits = List<(int, _RailTag)>.of(_railHits);
    _railHits.clear();
    return hits;
  }

  void reset() {
    firstStruck = null;
    railTouched = false;
  }

  @override
  void beginContact(Contact contact) {
    final a = contact.bodyA.userData;
    final b = contact.bodyB.userData;

    if (a is _BallTag && b is _RailTag) _railHits.add((a.id, b));
    if (b is _BallTag && a is _RailTag) _railHits.add((b.id, a));

    if (firstStruck != null) {
      if (a is _RailTag || b is _RailTag) railTouched = true;
      return;
    }
    if (a is! _BallTag || b is! _BallTag) return;
    // Only the cue ball's first contact decides legality.
    if (a.id == 0) firstStruck = b.id;
    if (b.id == 0) firstStruck = a.id;
  }
}
