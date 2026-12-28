import 'dart:math' as math;
import 'dart:ui';

import 'package:bluetooth_connected_gaming/games/pool/pool_aim.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_input.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_rules_engine.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_simulation.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_viewport.dart';
import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final landscape = PoolViewport(const Size(800, 400));
  final portrait = PoolViewport(const Size(400, 800));

  group('powerFromPull', () {
    test('a pull inside the dead zone is not a shot', () {
      expect(powerFromPull(-1), 0);
      expect(powerFromPull(pullDeadZone - 0.001), 0);
    });

    test('grows from the softest shot to full', () {
      expect(
        powerFromPull(pullDeadZone),
        closeTo(ShotCommand.minPower, 1e-9),
      );
      expect(powerFromPull(1), closeTo(1, 1e-9));
      expect(powerFromPull(5), closeTo(1, 1e-9));
    });

    test('half a pull is well under half power, for soft-shot control', () {
      expect(powerFromPull(0.5), lessThan(0.3));
    });
  });

  group('turnFromDrag', () {
    double turn(Offset from, Offset to, {int milliseconds = 16}) =>
        turnFromDrag(
          pivot: Offset.zero,
          from: from,
          to: to,
          elapsed: Duration(milliseconds: milliseconds),
        );

    test('a quick sweep takes the cue with the finger', () {
      // Up the screen on the right of the ball is anticlockwise.
      expect(
        turn(const Offset(200, 0), const Offset(200, -20)),
        closeTo(0.1, 1e-3),
      );
    });

    test('a slow drag turns it far more finely', () {
      final slow = turn(
        const Offset(200, 0),
        const Offset(200, -1),
        milliseconds: 100,
      );
      expect(slow, greaterThan(0));
      expect(slow, lessThan(1 / 200 / 4));
    });

    test('moving straight at or away from the ball turns nothing', () {
      expect(turn(const Offset(200, 0), const Offset(100, 0)), 0);
      expect(turn(Offset.zero, const Offset(3, 3)), 0);
    });

    test('a slip right beside the ball does not swing it wildly', () {
      expect(
        turn(const Offset(5, 0), const Offset(5, -10)).abs(),
        lessThan(.1),
      );
    });
  });

  group('aiming at balls', () {
    final rack = PoolSimulation().snapshot();

    test('touching near a ball points at its middle', () {
      final ball = rack.balls[1];
      expect(aimAt(rack, ball.x - 0.4, ball.y + 0.3), closeTo(0, 1e-9));
      expect(aimAt(rack, -5, 3), closeTo(math.pi / 2, 1e-9));
    });

    test('a turn opens on a ball the player may hit', () {
      const solids = PoolGameState(
        currentPlayer: PoolPlayer.two,
        groups: <PoolPlayer, BallGroup>{
          PoolPlayer.one: BallGroup.solids,
          PoolPlayer.two: BallGroup.stripes,
        },
      );
      final cueBeside = rack.withCueAt(6, 3);
      final angle = openingAim(cueBeside, solids);
      final target = AimPreview.trace(cueBeside, angle)!.targetId;
      expect(BallGroup.stripes.ids, contains(target));
    });
  });

  group('PoolViewport', () {
    test('the table stands upright on a portrait screen, head end down', () {
      expect(portrait.isUpright, isTrue);
      expect(landscape.isUpright, isFalse);
      expect(
        portrait.toScreen(-5, 0).dy,
        greaterThan(portrait.toScreen(5, 0).dy),
      );
    });

    test('toTable undoes toScreen both ways up', () {
      for (final viewport in <PoolViewport>[landscape, portrait]) {
        final (x, y) = viewport.toTable(viewport.toScreen(3, -2));
        expect(x, closeTo(3, 1e-9));
        expect(y, closeTo(-2, 1e-9));
      }
    });

    test('neither way up mirrors the table', () {
      // Turning from +x to +y must go anticlockwise on every screen.
      for (final viewport in <PoolViewport>[landscape, portrait]) {
        final origin = viewport.toScreen(0, 0);
        final x = viewport.toScreen(1, 0) - origin;
        final y = viewport.toScreen(0, 1) - origin;
        expect(x.dx * y.dy - x.dy * y.dx, lessThan(0));
      }
    });
  });
}
