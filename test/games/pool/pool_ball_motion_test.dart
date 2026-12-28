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

    test('a client glides to where the host says, and gets there', () {
      final motion = PoolBallMotion()
        ..advance(_ball(0, 0), 0.016, smooth: true)
        ..advance(_ball(1, 0), 0.016, smooth: true);
      expect(motion.balls.single.position.dx, inExclusiveRange(0, 1));

      for (var i = 0; i < 60; i++) {
        motion.advance(_ball(1, 0), 0.016, smooth: true);
      }
      expect(motion.balls.single.position, const Offset(1, 0));
    });

    test('the hardest shot never jumps on a client, and drops where aimed', () {
      // 90 units a second, the fastest the simulation allows, heard 20 times a
      // second and drawn 60 times.
      final motion = PoolBallMotion()..advance(_ball(-9, 4.7), 1 / 60);
      var before = motion.balls.single.position.dx;
      for (var x = -4.5; x < 9; x += 4.5) {
        for (var frame = 0; frame < 3; frame++) {
          motion.advance(_ball(x, 4.7), 1 / 60, smooth: true);
          final now = motion.balls.single.position.dx;
          expect(now - before, inExclusiveRange(0, 3));
          before = now;
        }
      }
      motion.advance(_ball(0, 0, pocketed: true), 1 / 60, smooth: true);
      expect(motion.balls.single.hole, const Offset(10.17, 5.17));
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
