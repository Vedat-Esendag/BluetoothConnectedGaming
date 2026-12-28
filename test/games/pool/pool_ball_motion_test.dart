import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/games/pool/pool_ball_motion.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

PoolSnapshot _ball(double x, double y, {bool pocketed = false}) => PoolSnapshot(
  balls: <BallSnapshot>[
    BallSnapshot(id: 3, x: x, y: y, pocketed: pocketed),
  ],
);

void main() {
  group('BallSpin', () {
    test('a quarter roll carries the number over the leading edge', () {
      final spin = BallSpin.facing.rolled(const Offset(1, 0), math.pi / 2);
      final out = spin.axes.sublist(6);
      expect(out[0], closeTo(1, 1e-9));
      expect(out[2], closeTo(0, 1e-9));
      // The line down the number is the axle, so it does not move.
      expect(spin.axes[4], closeTo(1, 1e-9));
    });

    test('a full roll brings the number back', () {
      final spin = BallSpin.facing.rolled(const Offset(0.6, 0.8), 2 * math.pi);
      for (var i = 0; i < 9; i++) {
        expect(spin.axes[i], closeTo(BallSpin.facing.axes[i], 1e-9));
      }
    });

    test('stays a rotation after many small rolls', () {
      var spin = BallSpin.facing;
      for (var i = 0; i < 20000; i++) {
        spin = spin.rolled(Offset.fromDirection(i * 0.37), 0.21);
      }
      for (var i = 0; i < 9; i += 3) {
        final [x, y, z] = spin.axes.sublist(i, i + 3);
        expect(x * x + y * y + z * z, closeTo(1, 1e-6));
      }
    });
  });

  group('PoolBallMotion', () {
    test('a ball moving up the upright table rolls up the screen', () {
      final motion = PoolBallMotion()..advance(_ball(0, 0), 0.016);
      final before = motion.balls.single.spin;
      motion.advance(_ball(0.1, 0), 0.016);
      final shown = motion.balls.single;
      expect(shown.position, const Offset(0.1, 0));
      final expected = before.rolled(
        const Offset(0, -1),
        0.1 / PoolTable.ballRadius,
      );
      for (var i = 0; i < 9; i++) {
        expect(shown.spin.axes[i], closeTo(expected.axes[i], 1e-9));
      }
    });

    test('a potted ball falls out of sight, and a new rack brings it back', () {
      final motion = PoolBallMotion()
        ..advance(_ball(9.5, 4.5), 0.016)
        ..advance(_ball(9.5, 4.5, pocketed: true), 0.1);
      expect(motion.balls.single.drop, inExclusiveRange(0, 1));

      motion.advance(_ball(9.5, 4.5, pocketed: true), 0.2);
      expect(motion.balls, isEmpty);

      motion.advance(_ball(5, 0), 0.016);
      expect(motion.balls.single.position, const Offset(5, 0));
      expect(motion.balls.single.drop, 0);
    });

    test('a potted ball falls into the pocket nearest to where it dropped', () {
      final motion = PoolBallMotion()
        ..advance(_ball(8, 4), 0.016)
        ..advance(_ball(9.9, 4.9, pocketed: true), 0.016);
      final corner = PoolTable.pockets.firstWhere((p) => p.x > 5 && p.y > 0);
      expect(motion.balls.single.hole, Offset(corner.x, corner.y));
    });

    test('the hardest shot still rolls at 30 frames a second', () {
      final motion = PoolBallMotion()..advance(_ball(-9, 0), 1 / 30);
      final before = motion.balls.single.spin.axes;
      motion.advance(_ball(-5.4, 0), 1 / 30);
      expect(motion.balls.single.spin.axes, isNot(before));
    });

    test('a ball put somewhere else does not roll there', () {
      final motion = PoolBallMotion()..advance(_ball(-9, 0), 0.016);
      final racked = motion.balls.single.spin.axes;
      motion.advance(_ball(9, 0), 0.016);
      expect(motion.balls.single.position, const Offset(9, 0));
      expect(motion.balls.single.spin.axes, racked);
    });
  });
}
