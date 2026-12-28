import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/games/pool/pool_snapshot.dart';

/// The fixed dimensions of the Pool table and the pure geometry on it.
///
/// Shared by the simulation, the aim preview and cue-ball placement. It needs
/// nothing but positions, so a client — which has snapshots but no physics
/// world (ADR-0003) — can answer the same questions the host can.
abstract final class PoolTable {
  /// Half the playing-surface length; valid x spans `[-halfWidth, halfWidth]`.
  static const double halfWidth = 10;

  /// Half the playing-surface width; valid y spans `[-halfHeight, halfHeight]`.
  static const double halfHeight = 5;

  /// A 57 mm ball on a 7-foot bar table, to scale: one unit is about 10 cm.
  static const double ballRadius = 0.29;

  /// Where the cue ball starts, and returns to after a scratch.
  static const (double, double) headSpot = (-halfWidth / 2, 0);

  /// Where the rack's apex sits, and where a spotted 8-ball returns to.
  static const (double, double) footSpot = (halfWidth / 2, 0);

  /// The holes, set just outside the cushion line as in the rendered table
  /// (`tool/art/pool_table.py`). A ball drops once its centre is over one.
  static const double _cornerInset = 0.17;
  static const double _sideInset = 0.42;
  static const double _cornerRadius = 0.66;
  static const double _sideRadius = 0.58;

  /// Each pocket's centre and radius.
  static const List<({double x, double y, double radius})> pockets =
      <({double x, double y, double radius})>[
        (
          x: -halfWidth - _cornerInset,
          y: -halfHeight - _cornerInset,
          radius: _cornerRadius,
        ),
        (
          x: halfWidth + _cornerInset,
          y: -halfHeight - _cornerInset,
          radius: _cornerRadius,
        ),
        (
          x: -halfWidth - _cornerInset,
          y: halfHeight + _cornerInset,
          radius: _cornerRadius,
        ),
        (
          x: halfWidth + _cornerInset,
          y: halfHeight + _cornerInset,
          radius: _cornerRadius,
        ),
        (x: 0, y: -halfHeight - _sideInset, radius: _sideRadius),
        (x: 0, y: halfHeight + _sideInset, radius: _sideRadius),
      ];

  /// How far each cushion stops short of a pocket's middle, and how much
  /// nearer it comes for every unit behind its nose. The slant is what makes a
  /// jaw: a ball can rattle between two of them and stay out.
  static const double _cornerGap = 0.86;
  static const double _cornerSlant = 0.8;
  static const double _sideGap = 0.66;
  static const double _sideSlant = 0.35;

  /// How deep the cushions are for the simulation: enough that nothing gets
  /// through one.
  static const double _cushionDepth = 1;

  /// The six cushions. Each is four corners: along its nose, which is the edge
  /// of the playing surface, then back along its far side.
  static final List<List<(double, double)>> cushions = <List<(double, double)>>[
    for (final side in const <double>[-1, 1]) ...<List<(double, double)>>[
      for (final end in const <double>[-1, 1])
        <(double, double)>[
          (end * _sideGap, side * halfHeight),
          (end * (halfWidth - _cornerGap), side * halfHeight),
          (
            end * (halfWidth - _cornerGap + _cushionDepth * _cornerSlant),
            side * (halfHeight + _cushionDepth),
          ),
          (
            end * (_sideGap - _cushionDepth * _sideSlant),
            side * (halfHeight + _cushionDepth),
          ),
        ],
      <(double, double)>[
        (side * halfWidth, -halfHeight + _cornerGap),
        (side * halfWidth, halfHeight - _cornerGap),
        (
          side * (halfWidth + _cushionDepth),
          halfHeight - _cornerGap + _cushionDepth * _cornerSlant,
        ),
        (
          side * (halfWidth + _cushionDepth),
          -halfHeight + _cornerGap - _cushionDepth * _cornerSlant,
        ),
      ],
    ],
  ];

  /// A ball this far past the cushion line can only be going down, even if a
  /// very fast one has skipped over the edge of the hole.
  static const double _pointOfNoReturn = 0.3;

  /// Whether a ball centred at ([x], [y]) has dropped.
  static bool isPocketed(double x, double y) =>
      x.abs() > halfWidth + _pointOfNoReturn ||
      y.abs() > halfHeight + _pointOfNoReturn ||
      pockets.any(
        (pocket) => _distance(x, y, pocket.x, pocket.y) < pocket.radius,
      );

  /// The breaker plays from behind this line, at the head end.
  static const double headString = -halfWidth / 2;

  /// Kept between a placed ball and its neighbours, so that rounding a
  /// position for the wire can never turn a legal spot into an overlap.
  static const double _placementGap = 0.01;

  /// Whether a ball could rest at ([x], [y]): on the cloth, clear of every
  /// pocket, and touching no ball in [snapshot] other than [ignoring]. For a
  /// break it must also be [behindHeadString].
  static bool isClear(
    PoolSnapshot snapshot,
    double x,
    double y, {
    required int ignoring,
    bool behindHeadString = false,
  }) {
    if (!x.isFinite || !y.isFinite) return false;
    if (behindHeadString && x > headString) return false;
    if (x.abs() > halfWidth - ballRadius) return false;
    if (y.abs() > halfHeight - ballRadius) return false;
    if (isPocketed(x, y)) return false;
    return snapshot.balls.every(
      (ball) =>
          ball.id == ignoring ||
          ball.pocketed ||
          _distance(x, y, ball.x, ball.y) >= ballRadius * 2 + _placementGap,
    );
  }

  static double _distance(double ax, double ay, double bx, double by) =>
      math.sqrt((ax - bx) * (ax - bx) + (ay - by) * (ay - by));
}

/// Where a shot would go, up to the cue ball's first contact.
///
/// Plain numbers in table space. It deliberately stops at the first contact:
/// showing everything after it would play the shot for the player.
class AimPreview {
  const AimPreview({
    required this.startX,
    required this.startY,
    required this.endX,
    required this.endY,
    this.targetId,
    this.targetDirX = 0,
    this.targetDirY = 0,
  });

  /// Trace a shot at [angle] from the cue ball in [snapshot], or null if the
  /// cue ball is not on the table.
  static AimPreview? trace(PoolSnapshot snapshot, double angle) {
    final cue = snapshot.balls.first;
    if (cue.pocketed) return null;
    final dx = math.cos(angle);
    final dy = math.sin(angle);

    var travel = _distanceToEdge(cue.x, cue.y, dx, dy);
    BallSnapshot? target;
    for (final ball in snapshot.balls.skip(1)) {
      if (ball.pocketed) continue;
      final distance = _distanceToCircle(
        ball.x - cue.x,
        ball.y - cue.y,
        dx,
        dy,
        reach: PoolTable.ballRadius * 2,
      );
      if (distance == null || distance >= travel) continue;
      travel = distance;
      target = ball;
    }

    final endX = cue.x + dx * travel;
    final endY = cue.y + dy * travel;
    const contactDistance = PoolTable.ballRadius * 2;
    return AimPreview(
      startX: cue.x,
      startY: cue.y,
      endX: endX,
      endY: endY,
      targetId: target?.id,
      targetDirX: target == null ? 0 : (target.x - endX) / contactDistance,
      targetDirY: target == null ? 0 : (target.y - endY) / contactDistance,
    );
  }

  /// Centre of the cue ball now.
  final double startX;
  final double startY;

  /// Centre of the cue ball at first contact: the "ghost ball".
  final double endX;
  final double endY;

  /// The ball it would hit first, or null if it reaches a cushion first.
  final int? targetId;

  /// Direction [targetId] would set off in, as a unit vector.
  final double targetDirX;
  final double targetDirY;

  /// Distance the cue ball rolls before it meets a cushion or drops.
  static double _distanceToEdge(double x, double y, double dx, double dy) {
    var nearest = double.infinity;
    void consider(double? distance) {
      if (distance != null && distance < nearest) nearest = distance;
    }

    for (final pocket in PoolTable.pockets) {
      consider(
        _distanceToCircle(
          pocket.x - x,
          pocket.y - y,
          dx,
          dy,
          reach: pocket.radius,
        ),
      );
    }
    for (final corners in PoolTable.cushions) {
      // The far side of a cushion can never be reached.
      for (final (from, to) in <(int, int)>[(0, 1), (1, 2), (3, 0)]) {
        consider(_distanceToWall(corners[from], corners[to], x, y, dx, dy));
      }
      for (final (cornerX, cornerY) in corners.take(2)) {
        consider(
          _distanceToCircle(
            cornerX - x,
            cornerY - y,
            dx,
            dy,
            reach: PoolTable.ballRadius,
          ),
        );
      }
    }
    // Every way off the table is blocked by one of those.
    return nearest.isFinite ? nearest : 0;
  }

  /// Distance a ball at ([x], [y]) rolls before touching the straight wall
  /// between [from] and [to], or null if it misses.
  static double? _distanceToWall(
    (double, double) from,
    (double, double) to,
    double x,
    double y,
    double dx,
    double dy,
  ) {
    final length = PoolTable._distance(from.$1, from.$2, to.$1, to.$2);
    final alongX = (to.$1 - from.$1) / length;
    final alongY = (to.$2 - from.$2) / length;
    // How far the ball is from the wall's line, and how fast it closes in.
    final offset = (x - from.$1) * alongY - (y - from.$2) * alongX;
    final closing = -(dx * alongY - dy * alongX) * offset.sign;
    if (closing <= 0) return null;
    final travel = math
        .max(
          0,
          (offset.abs() - PoolTable.ballRadius) / closing,
        )
        .toDouble();
    final reached =
        (x + dx * travel - from.$1) * alongX +
        (y + dy * travel - from.$2) * alongY;
    return reached < 0 || reached > length ? null : travel;
  }

  /// Distance travelled along (dx, dy) before coming within [reach] of a point
  /// that lies ([toX], [toY]) away, or null if it never does.
  static double? _distanceToCircle(
    double toX,
    double toY,
    double dx,
    double dy, {
    required double reach,
  }) {
    final along = toX * dx + toY * dy;
    if (along <= 0) return null;
    final offLineSquared = toX * toX + toY * toY - along * along;
    final depthSquared = reach * reach - offLineSquared;
    if (depthSquared <= 0) return null;
    return math.max(0, along - math.sqrt(depthSquared));
  }
}
