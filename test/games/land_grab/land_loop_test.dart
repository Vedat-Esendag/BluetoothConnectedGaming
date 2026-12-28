import 'dart:math';

import 'package:bluetooth_connected_gaming/games/land_grab/land_loop.dart';
import 'package:flutter_test/flutter_test.dart';

import 'loops.dart';

/// A finger going around (150, 200), [turns] times, with a wobble.
List<Point<int>> _circle({double turns = 1, int points = 900}) => <Point<int>>[
  for (var i = 0; i < points; i++)
    Point<int>(
      (150 + (100 + i % 2) * cos(2 * pi * turns * i / points)).round(),
      (200 + (100 + i % 2) * sin(2 * pi * turns * i / points)).round(),
    ),
];

void main() {
  group('a stroke', () {
    test('becomes a short list of points that keeps its shape', () {
      final loop = LandLoop.fromStroke(_circle())!;
      expect(loop.points.length, lessThanOrEqualTo(LandLoop.maxPoints));
      expect(loop.length, closeTo(2 * pi * 100, 15));
      expect(loop.encloses(const Point<int>(150, 200)), isTrue);
      expect(loop.encloses(const Point<int>(150, 290)), isTrue);
      expect(loop.encloses(const Point<int>(150, 310)), isFalse);
    });

    test('fits even when it scribbles all over the map', () {
      final random = Random(1);
      final loop = LandLoop.fromStroke(<Point<int>>[
        for (var i = 0; i < 2000; i++)
          Point<int>(random.nextInt(301), random.nextInt(401)),
      ])!;
      expect(loop.points.length, lessThanOrEqualTo(LandLoop.maxPoints));
    });

    test('is no loop if it is a shaky tap', () {
      expect(
        LandLoop.fromStroke(const <Point<int>>[
          Point<int>(100, 100),
          Point<int>(104, 100),
          Point<int>(104, 104),
        ]),
        isNull,
      );
    });

    test('is no loop if the finger hardly moved or went straight', () {
      const at = Point<int>(5, 5);
      expect(LandLoop.fromStroke(const <Point<int>>[]), isNull);
      expect(LandLoop.fromStroke(const <Point<int>>[at]), isNull);
      expect(
        LandLoop.fromStroke(<Point<int>>[
          for (var x = 0; x < 100; x++) Point<int>(x, 7),
        ]),
        isNull,
      );
    });
  });

  test('the closing stretch counts towards the length', () {
    expect(squareAround(const Point<int>(50, 50)).length, 160);
  });

  test('direction does not matter', () {
    final square = squareAround(const Point<int>(50, 50));
    final reversed = LandLoop(square.points.reversed.toList());
    expect(reversed.encloses(const Point<int>(50, 50)), isTrue);
    expect(reversed.encloses(const Point<int>(80, 50)), isFalse);
  });

  test('going past the start still encloses the overlap', () {
    final loop = LandLoop.fromStroke(_circle(turns: 1.3))!;
    expect(loop.encloses(const Point<int>(150, 200)), isTrue);
    expect(loop.encloses(const Point<int>(200, 250)), isTrue);
  });

  test('both halves of a figure of eight are inside', () {
    final eight = LandLoop(const <Point<int>>[
      Point<int>(0, 0),
      Point<int>(100, 100),
      Point<int>(100, 0),
      Point<int>(0, 100),
    ]);
    expect(eight.encloses(const Point<int>(10, 50)), isTrue);
    expect(eight.encloses(const Point<int>(90, 50)), isTrue);
    expect(eight.encloses(const Point<int>(50, 10)), isFalse);
  });

  test('a thin loop snaking to every corner is longer than a plain one', () {
    // Judging by area would let this line win everything it touches.
    final snake = LandLoop(const <Point<int>>[
      Point<int>(20, 20),
      Point<int>(280, 20),
      Point<int>(280, 200),
      Point<int>(20, 200),
      Point<int>(20, 380),
      Point<int>(280, 380),
      Point<int>(280, 376),
      Point<int>(24, 376),
      Point<int>(24, 204),
      Point<int>(284, 204),
      Point<int>(284, 16),
      Point<int>(20, 16),
    ]);
    expect(snake.length, greaterThan(everything.length));
  });
}
