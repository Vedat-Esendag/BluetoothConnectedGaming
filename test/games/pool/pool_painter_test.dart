import 'package:bluetooth_connected_gaming/games/pool/pool_art.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_painter.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_snapshot.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_viewport.dart';
import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockArt extends Mock implements PoolArt {}

class _MockCanvas extends Mock implements Canvas {}

void main() {
  late _MockArt art;
  late _MockCanvas canvas;
  late PoolPainter painter;
  final viewport = PoolViewport(const Size(400, 800));
  const snapshot = PoolSnapshot(
    balls: <BallSnapshot>[
      BallSnapshot(id: 0, x: 5, y: 5, pocketed: false),
    ],
  );
  const shot = ShotCommand(angle: 0, power: 1);

  setUpAll(() {
    registerFallbackValue(_MockCanvas());
    registerFallbackValue(Offset.zero);
    registerFallbackValue(Paint());
  });

  setUp(() {
    art = _MockArt();
    canvas = _MockCanvas();
    painter = PoolPainter(canvas, viewport, art);
  });

  /// How far the tip is from the middle of the ball, in ball radii, and how
  /// solid the cue is.
  (double, double) cueAt(double progress, {bool isOpponent = false}) {
    painter.paintAim(
      snapshot,
      shot,
      strikeProgress: progress,
      isOpponent: isOpponent,
    );
    final captured = verify(
      () => art.paintCue(
        any(),
        captureAny(),
        any(),
        any(),
        opacity: captureAny(named: 'opacity'),
      ),
    ).captured;
    final tip = captured.first as Offset;
    final gap = (tip - viewport.toScreen(5, 5)).distance;
    return (
      gap / viewport.scale / PoolTable.ballRadius,
      captured.last as double,
    );
  }

  int linesDrawn() =>
      verify(() => canvas.drawLine(any(), any(), any())).callCount;

  test('the cue meets the ball, runs on through it and fades', () {
    final (drawn, _) = cueAt(0);
    final (meeting, solid) = cueAt(1);
    final (after, faded) = cueAt(2);

    expect(drawn, greaterThan(3));
    expect(meeting, closeTo(1, 1e-6));
    expect(solid, 1);
    expect(after, greaterThan(meeting), reason: 'past the ball, other side');
    expect(faded, 0);
  });

  test('the line shows for your own shot, until it is struck', () {
    cueAt(0);
    expect(linesDrawn(), greaterThan(0));

    cueAt(1.5);
    verifyNever(() => canvas.drawLine(any(), any(), any()));
  });

  test("the other player's shot is only a cue", () {
    cueAt(0, isOpponent: true);
    verifyNever(() => canvas.drawLine(any(), any(), any()));
  });

  test('the head string crosses the table where the breaker must stay', () {
    painter.paintHeadString();
    final ends = verify(
      () => canvas.drawLine(captureAny(), captureAny(), any()),
    ).captured.cast<Offset>();
    for (final end in ends) {
      expect(viewport.toTable(end).$1, closeTo(PoolTable.headString, 1e-6));
    }
  });
}
