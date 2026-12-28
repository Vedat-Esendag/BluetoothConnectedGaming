import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_snapshot.dart';

/// Which way a ball is turned: three unit vectors, each (right, down, towards
/// the viewer), pointing across its number, down its number and out through it.
class BallSpin {
  const BallSpin(this.axes);

  /// The number upright and facing the viewer.
  static const BallSpin facing = BallSpin(<double>[1, 0, 0, 0, 1, 0, 0, 0, 1]);

  /// The three vectors, one after another.
  final List<double> axes;

  /// This ball after its top has rolled [distance] ball radii along the unit
  /// vector [heading].
  BallSpin rolled(Offset heading, double distance) {
    final (cos, sin) = (math.cos(distance), math.sin(distance));
    final next = <double>[];
    for (var i = 0; i < axes.length; i += 3) {
      final along = axes[i] * heading.dx + axes[i + 1] * heading.dy;
      final up = axes[i + 2];
      final change = along * cos + up * sin - along;
      next.addAll(<double>[
        axes[i] + change * heading.dx,
        axes[i + 1] + change * heading.dy,
        up * cos - along * sin,
      ]);
    }
    return BallSpin(next);
  }

  /// This ball after turning by [angle] radians without rolling.
  BallSpin turned(double angle) {
    final (cos, sin) = (math.cos(angle), math.sin(angle));
    return BallSpin(<double>[
      for (var i = 0; i < axes.length; i += 3) ...<double>[
        axes[i] * cos - axes[i + 1] * sin,
        axes[i] * sin + axes[i + 1] * cos,
        axes[i + 2],
      ],
    ]);
  }
}

/// How one ball should be drawn right now.
class ShownBall {
  ShownBall._(this.id, this.position, this.spin) : _target = position;

  final int id;

  /// Where it is, in table units.
  Offset position;

  /// Which way it is turned, as seen on an upright table.
  BallSpin spin;

  /// How far it has fallen into a pocket: 0 on the table, 1 out of sight.
  double drop = 0;

  /// The pocket it is falling into, once [drop] is above 0.
  Offset hole = Offset.zero;

  /// Where the last snapshot had it, and how far that was from the one before.
  Offset _target;
  Offset _lastStep = Offset.zero;
}

/// Turns a series of snapshots into balls that roll, and that fall into the
/// pockets instead of vanishing.
///
/// Purely for show. A snapshot carries only positions, so each phone works out
/// the rolling for itself and the two may differ. Nothing here feeds back into
/// the simulation (ADR-0003).
class PoolBallMotion {
  /// Any further than this between two frames of a simulation is a ball being
  /// put somewhere. A client cannot tell: at 20 snapshots a second a hard shot
  /// covers more than this between two, so there balls always glide.
  static const double _jump = 3;

  /// How long a ball takes to fall out of sight, in seconds.
  static const double _dropTime = 0.22;

  /// How quickly a smoothed ball catches up with its snapshot, in seconds.
  static const double _catchUpTime = 0.04;

  /// The holes in the rendered table, just outside the cushion line. Only for
  /// show: a ball drops where [PoolTable.pockets] says.
  static final List<Offset> _holes = <Offset>[
    for (final pocket in PoolTable.pockets)
      Offset(
        pocket.x + 0.17 * pocket.x.sign,
        pocket.y + (pocket.x == 0 ? 0.42 : 0.17) * pocket.y.sign,
      ),
  ];

  final Map<int, ShownBall> _balls = <int, ShownBall>{};

  /// Every ball still in sight.
  Iterable<ShownBall> get balls => _balls.values.where((b) => b.drop < 1);

  /// Move on by [dt] seconds, to the table in [snapshot].
  ///
  /// With [smooth], balls glide between snapshots instead of stepping. A client
  /// needs it, because it hears from the host only 20 times a second.
  void advance(PoolSnapshot snapshot, double dt, {bool smooth = false}) {
    for (final ball in snapshot.balls) {
      final target = Offset(ball.x, ball.y);
      final shown = _balls[ball.id];
      if (ball.pocketed) {
        if (shown != null) _fall(shown, dt);
      } else if (shown == null ||
          shown.drop > 0 ||
          (!smooth && (target - shown.position).distance > _jump)) {
        _balls[ball.id] = ShownBall._(ball.id, target, _racked(ball.id));
      } else {
        if (target != shown._target) {
          shown
            .._lastStep = target - shown._target
            .._target = target;
        }
        final step = target - shown.position;
        final share = smooth && step.distance > 0.005
            ? 1 - math.exp(-dt / _catchUpTime)
            : 1.0;
        _roll(shown, step * share);
      }
    }
  }

  void _roll(ShownBall ball, Offset step) {
    final distance = step.distance;
    if (distance == 0) return;
    ball.position += step;
    // The upright table has x running up the screen and y running left.
    final heading = Offset(-step.dy, -step.dx) / distance;
    ball.spin = ball.spin.rolled(heading, distance / PoolTable.ballRadius);
  }

  void _fall(ShownBall ball, double dt) {
    if (ball.drop == 0) {
      // A snapshot does not say where a potted ball went, so it is taken to
      // have kept going the way it was.
      final heading = ball._target + ball._lastStep;
      ball.hole = _holes.reduce(
        (a, b) => (a - heading).distance <= (b - heading).distance ? a : b,
      );
    }
    ball.drop = math.min(1, ball.drop + dt / _dropTime);
  }

  /// Every ball is racked with its number roughly up, but none quite alike.
  static BallSpin _racked(int id) {
    final random = math.Random(id);
    return BallSpin.facing
        .turned((random.nextDouble() - 0.5) * 1.2)
        .rolled(
          Offset.fromDirection(random.nextDouble() * 2 * math.pi),
          random.nextDouble() * 0.3,
        );
  }
}
