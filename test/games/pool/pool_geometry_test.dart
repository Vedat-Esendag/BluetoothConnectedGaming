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

    test('runs on into a pocket, and stops at a jaw', () {
      final table = rack.withCueAt(-6, -1);
      double endFor(double toX, double toY) => AimPreview.trace(
        table,
        math.atan2(toY + 1, toX + 6),
      )!.endY;
      expect(endFor(-10, -5), lessThan(-4.6), reason: 'over the corner hole');

      final jaw = AimPreview.trace(table, math.atan2(-4, -3.5))!;
      final (noseX, noseY) = (-PoolTable.halfWidth + 0.86, -5.0);
      final gap = math.sqrt(
        math.pow(jaw.endX - noseX, 2) + math.pow(jaw.endY - noseY, 2),
      );
      expect(gap, closeTo(PoolTable.ballRadius, 1e-6));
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
