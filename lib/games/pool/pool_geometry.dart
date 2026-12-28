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

  /// A ball drops when its centre comes within a pocket's radius. Corners are
  /// larger because the two cushions hold a ball's centre away from them. Both
  /// are a little more forgiving than a real table, for aiming with a thumb.
  static const double _cornerRadius = 0.86;
  static const double _sideRadius = 0.64;

  /// Each pocket's centre and radius.
  static const List<({double x, double y, double radius})> pockets =
      <({double x, double y, double radius})>[
        (x: -halfWidth, y: -halfHeight, radius: _cornerRadius),
        (x: halfWidth, y: -halfHeight, radius: _cornerRadius),
        (x: -halfWidth, y: halfHeight, radius: _cornerRadius),
        (x: halfWidth, y: halfHeight, radius: _cornerRadius),
        (x: 0, y: -halfHeight, radius: _sideRadius),
        (x: 0, y: halfHeight, radius: _sideRadius),
      ];

  /// Whether a ball centred at ([x], [y]) has dropped.
  static bool isPocketed(double x, double y) => pockets.any(
    (pocket) => _distance(x, y, pocket.x, pocket.y) < pocket.radius,
  );

  /// Kept between a placed ball and its neighbours, so that rounding a
  /// position for the wire can never turn a legal spot into an overlap.
  static const double _placementGap = 0.01;

  /// Whether a ball could rest at ([x], [y]): on the cloth, clear of every
  /// pocket, and touching no ball in [snapshot] other than [ignoring].
  static bool isClear(
    PoolSnapshot snapshot,
    double x,
    double y, {
    required int ignoring,
  }) {
    if (!x.isFinite || !y.isFinite) return false;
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

    var travel = _distanceToCushion(cue.x, cue.y, dx, dy);
    BallSnapshot? target;
    for (final ball in snapshot.balls.skip(1)) {
      if (ball.pocketed) continue;
      final distance = _distanceToBall(cue, ball, dx, dy);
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

  static double _distanceToCushion(double x, double y, double dx, double dy) {
    double along(double position, double direction, double half) {
      if (direction == 0) return double.infinity;
      final limit = (half - PoolTable.ballRadius) * direction.sign;
      return math.max(0, (limit - position) / direction);
    }

    return math.min(
      along(x, dx, PoolTable.halfWidth),
      along(y, dy, PoolTable.halfHeight),
    );
  }

  /// Distance the cue ball rolls before touching [ball], or null if it misses.
  static double? _distanceToBall(
    BallSnapshot cue,
    BallSnapshot ball,
    double dx,
    double dy,
  ) {
    final toX = ball.x - cue.x;
    final toY = ball.y - cue.y;
    final along = toX * dx + toY * dy;
    if (along <= 0) return null;
    final offLineSquared = toX * toX + toY * toY - along * along;
    const reach = PoolTable.ballRadius * 2;
    final depthSquared = reach * reach - offLineSquared;
    if (depthSquared <= 0) return null;
    return math.max(0, along - math.sqrt(depthSquared));
  }
}
