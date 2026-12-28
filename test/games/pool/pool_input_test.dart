import 'dart:math' as math;
import 'dart:ui';

import 'package:bluetooth_connected_gaming/games/pool/pool_input.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_viewport.dart';
import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final landscape = PoolViewport(const Size(800, 400));
  final portrait = PoolViewport(const Size(400, 800));

  ShotCommand? pull(Offset drag, {PoolViewport? viewport}) =>
      shotFromDrag(drag, viewport: viewport ?? landscape, maxDragDistance: 100);

  group('shotFromDrag (slingshot aiming)', () {
    test('a drag inside the dead zone is not a shot', () {
      expect(pull(Offset.zero), isNull);
      expect(pull(const Offset(11, 0)), isNull);
      expect(pull(const Offset(13, 0)), isNotNull);
    });

    test('power grows from the softest shot to full', () {
      expect(
        pull(const Offset(12.001, 0))!.power,
        closeTo(ShotCommand.minPower, 1e-3),
      );
      expect(pull(const Offset(100, 0))!.power, closeTo(1, 1e-9));
      expect(pull(const Offset(500, 0))!.power, closeTo(1, 1e-9));
    });

    test('half a drag is well under half power, for soft-shot control', () {
      expect(pull(const Offset(50, 0))!.power, lessThan(0.3));
    });

    test('dragging down a landscape screen shoots up the table', () {
      expect(pull(const Offset(0, 80))!.angle, closeTo(math.pi / 2, 1e-9));
    });

    test('dragging left on a landscape screen shoots right', () {
      expect(pull(const Offset(-80, 0))!.angle, closeTo(0, 1e-9));
    });

    test('dragging down a portrait screen breaks towards the rack', () {
      final shot = pull(const Offset(0, 80), viewport: portrait)!;
      expect(shot.angle, closeTo(0, 1e-9));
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
