import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_simulation.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_snapshot.dart';
import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AimPreview', () {
    final rack = PoolSimulation().snapshot();

    test('stops touching the first ball in the way', () {
      final preview = AimPreview.trace(rack, 0)!;
      expect(preview.targetId, 1);
      expect(
        rack.balls[1].x - preview.endX,
        closeTo(PoolTable.ballRadius * 2, 1e-9),
      );
      expect(preview.targetDirX, closeTo(1, 1e-9));
    });

    test('stops at the cushion when nothing is in the way', () {
      final preview = AimPreview.trace(rack, math.pi)!;
      expect(preview.targetId, isNull);
      expect(
        preview.endX,
        closeTo(-PoolTable.halfWidth + PoolTable.ballRadius, 1e-9),
      );
    });

    test('has nothing to show without a cue ball', () {
      final scratched = PoolSnapshot(
        balls: <BallSnapshot>[
          const BallSnapshot(id: 0, x: 0, y: 0, pocketed: true),
          ...rack.balls.skip(1),
        ],
      );
      expect(AimPreview.trace(scratched, 0), isNull);
    });

    test('names the ball the simulation then strikes', () {
      for (var angle = -0.3; angle <= 0.3; angle += 0.017) {
        final preview = AimPreview.trace(rack, angle)!;
        if (preview.targetId == null) continue;
        final sim = PoolSimulation()
          ..beginShot()
          ..step(<ShotCommand>[ShotCommand(angle: angle, power: 0.5)]);
        while (sim.firstBallStruck == null && !sim.isAtRest) {
          sim.step();
        }
        expect(sim.firstBallStruck, preview.targetId, reason: 'angle $angle');
      }
    });
  });
}
