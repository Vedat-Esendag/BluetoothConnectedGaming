import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/games/pool/pool_art.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_ball_motion.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_snapshot.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_viewport.dart';
import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';
import 'package:flutter/animation.dart';
import 'package:flutter/painting.dart';

/// Draws one frame of Pool. It only reads what it is given, so the look of the
/// table can change without touching the game.
class PoolPainter {
  PoolPainter(this._canvas, this._viewport, this._art);

  final Canvas _canvas;
  final PoolViewport _viewport;
  final PoolArt _art;

  static const double _cuePullback = 3;
  static const double _followThrough = 1.2;
  static const Color _guide = Color(0xF2FFFFFF);

  double get _ballRadius => PoolTable.ballRadius * _viewport.scale;

  /// The table, its pockets and the floor round it.
  void paintTable() => _art.paintTable(
    _canvas,
    _viewport.toScreen(0, 0),
    _viewport.scale,
    isUpright: _viewport.isUpright,
  );

  /// Every ball in sight, including any still falling into a pocket.
  void paintBalls(Iterable<ShownBall> balls) {
    for (final ball in balls) {
      if (ball.drop == 0) {
        _art.paintBallShadow(_canvas, _screen(ball.position), _ballRadius);
      }
    }
    balls.forEach(_paintBall);
  }

  /// The line the breaker plays from behind.
  void paintHeadString() => _canvas.drawLine(
    _viewport.toScreen(PoolTable.headString, -PoolTable.halfHeight),
    _viewport.toScreen(PoolTable.headString, PoolTable.halfHeight),
    _line(const Color(0x59FFFFFF)),
  );

  /// A ring round the cue ball, for when it may be picked up.
  void paintPickUpRing(Offset cueBall) => _canvas.drawCircle(
    _screen(cueBall),
    _ballRadius * 2.1,
    _line(const Color(0xB3FFFFFF)),
  );

  /// The line of a shot up to its first contact, and the cue drawn back by its
  /// power. [strikeProgress] runs from 0 to 1 as the released cue swings in,
  /// and on to 2 as it follows through and fades. [snapshot] must still have the
  /// cue ball where it was struck. When [isOpponent], there is only the cue.
  void paintAim(
    PoolSnapshot snapshot,
    ShotCommand? aim, {
    required double strikeProgress,
    bool isOpponent = false,
  }) {
    if (aim == null) return;
    if (isOpponent || strikeProgress > 1) {
      final ball = snapshot.balls.first;
      _paintCue(_viewport.toScreen(ball.x, ball.y), aim, strikeProgress);
      return;
    }
    final preview = AimPreview.trace(snapshot, aim.angle);
    if (preview == null) return;
    final start = _viewport.toScreen(preview.startX, preview.startY);
    final end = _viewport.toScreen(preview.endX, preview.endY);
    final line = _line(_guide);

    final path = end - start;
    // From the edge of the cue ball to the edge of the ghost ball.
    if (path.distance > _ballRadius * 2) {
      final edge = path / path.distance * _ballRadius;
      _canvas.drawLine(start + edge * 1.5, end - edge, line);
    }
    _canvas
      ..drawCircle(end, _ballRadius, Paint()..color = const Color(0x26FFFFFF))
      ..drawCircle(end, _ballRadius, line);
    if (preview.targetId != null) {
      Offset ahead(double reach) => _viewport.toScreen(
        preview.endX + preview.targetDirX * reach * PoolTable.ballRadius,
        preview.endY + preview.targetDirY * reach * PoolTable.ballRadius,
      );
      _canvas.drawLine(ahead(3.4), ahead(8), line);
    }
    _paintCue(start, aim, strikeProgress);
  }

  Offset _screen(Offset table) => _viewport.toScreen(table.dx, table.dy);

  Paint _line(Color color) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 2;

  void _paintCue(Offset ball, ShotCommand aim, double strikeProgress) {
    // One table unit, in screen pixels, pointing back towards the shooter.
    final backwards =
        _viewport.toScreen(-math.cos(aim.angle), -math.sin(aim.angle)) -
        _viewport.toScreen(0, 0);
    // The cue speeds up all the way to the ball, then runs on and slows down.
    final swing = strikeProgress.clamp(0.0, 1.0);
    final after = (strikeProgress - 1).clamp(0.0, 1.0);
    final drawnBack =
        (0.15 + aim.power * _cuePullback) * (1 - swing * swing) -
        _followThrough * aim.power * Curves.easeOut.transform(after);
    _art.paintCue(
      _canvas,
      ball + backwards * (PoolTable.ballRadius + drawnBack),
      backwards.direction,
      _viewport.scale,
      opacity: 1 - after * after,
    );
  }

  void _paintBall(ShownBall ball) {
    final at = _screen(Offset.lerp(ball.position, ball.hole, ball.drop)!);
    final radius = _ballRadius * (1 - ball.drop * 0.35);
    _art.paintBall(
      _canvas,
      ball.id,
      at,
      radius,
      spin: _viewport.isUpright ? ball.spin : ball.spin.turned(math.pi / 2),
      place: (at - _viewport.toScreen(0, 0)) / _viewport.scale,
    );
    if (ball.drop > 0) {
      _canvas.drawCircle(
        at,
        radius + 0.5,
        Paint()..color = Color.fromRGBO(0, 0, 0, ball.drop),
      );
    }
  }
}
