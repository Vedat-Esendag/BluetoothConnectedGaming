import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_rules_engine.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_snapshot.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_viewport.dart';
import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';
import 'package:flutter/material.dart';

/// Draws one frame of Pool. It only reads what it is given, so the look of the
/// table can change without touching the game.
class PoolPainter {
  PoolPainter(this._canvas, this._viewport);

  final Canvas _canvas;
  final PoolViewport _viewport;

  static const double _cueLength = 9;
  static const double _cuePullback = 3;

  static const Color _cloth = Color(0xFF14552B);
  static const Color _pocket = Color(0xFF06210F);
  static const Color _guide = Color(0xCCFFFFFF);
  static const Color _cueWood = Color(0xFFD9B27C);

  /// The usual ball colours: 1 to 7, and again as stripes on 9 to 15.
  static const List<Color> _colors = <Color>[
    Color(0xFFF2C21A),
    Color(0xFF1F4FA8),
    Color(0xFFD0312D),
    Color(0xFF5B2C83),
    Color(0xFFE9762B),
    Color(0xFF1E7B45),
    Color(0xFF7A1F2B),
  ];

  /// The cloth and its pockets.
  void paintTable() {
    _canvas.drawRect(
      Rect.fromPoints(
        _viewport.toScreen(-PoolTable.halfWidth, -PoolTable.halfHeight),
        _viewport.toScreen(PoolTable.halfWidth, PoolTable.halfHeight),
      ),
      Paint()..color = _cloth,
    );
    for (final pocket in PoolTable.pockets) {
      _canvas.drawCircle(
        _viewport.toScreen(pocket.x, pocket.y),
        pocket.radius * _viewport.scale,
        Paint()..color = _pocket,
      );
    }
  }

  /// Every ball still on the table.
  void paintBalls(PoolSnapshot snapshot) {
    for (final ball in snapshot.balls) {
      if (!ball.pocketed) {
        _paintBall(ball.id, _viewport.toScreen(ball.x, ball.y));
      }
    }
  }

  /// The line of a shot up to its first contact, and the cue drawn back by its
  /// power. [strikeProgress] runs from 0 to 1 as the released cue swings in.
  void paintAim(
    PoolSnapshot snapshot,
    ShotCommand? aim, {
    required double strikeProgress,
  }) {
    if (aim == null) return;
    final preview = AimPreview.trace(snapshot, aim.angle);
    if (preview == null) return;
    final start = _viewport.toScreen(preview.startX, preview.startY);
    final end = _viewport.toScreen(preview.endX, preview.endY);
    final radius = PoolTable.ballRadius * _viewport.scale;
    final line = Paint()
      ..color = _guide
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    _canvas
      ..drawLine(start, end, line)
      ..drawCircle(end, radius, line);
    if (preview.targetId != null) {
      const reach = PoolTable.ballRadius * 5;
      _canvas.drawLine(
        end,
        _viewport.toScreen(
          preview.endX + preview.targetDirX * reach,
          preview.endY + preview.targetDirY * reach,
        ),
        line,
      );
    }
    _paintCue(start, aim, 1 - strikeProgress.clamp(0.0, 1.0));
  }

  void _paintCue(Offset ball, ShotCommand aim, double drawnBack) {
    // One table unit, in screen pixels, pointing back towards the shooter.
    final backwards =
        _viewport.toScreen(-math.cos(aim.angle), -math.sin(aim.angle)) -
        _viewport.toScreen(0, 0);
    final gap =
        PoolTable.ballRadius + (0.15 + aim.power * _cuePullback) * drawnBack;
    _canvas.drawLine(
      ball + backwards * gap,
      ball + backwards * (gap + _cueLength),
      Paint()
        ..color = _cueWood
        ..strokeCap = StrokeCap.round
        ..strokeWidth = PoolTable.ballRadius * _viewport.scale * 0.5,
    );
  }

  void _paintBall(int id, Offset center) {
    final radius = PoolTable.ballRadius * _viewport.scale;
    final color = switch (id) {
      PoolRulesEngine.cueBall => Colors.white,
      PoolRulesEngine.eightBall => Colors.black,
      _ => _colors[(id % 8) - 1],
    };
    if (!BallGroup.stripes.ids.contains(id)) {
      _canvas.drawCircle(center, radius, Paint()..color = color);
      return;
    }
    // A white ball with a coloured band across its middle.
    final outline = Rect.fromCircle(center: center, radius: radius);
    _canvas
      ..drawCircle(center, radius, Paint()..color = Colors.white)
      ..save()
      ..clipPath(Path()..addOval(outline))
      ..drawRect(
        Rect.fromCenter(
          center: center,
          width: radius * 2,
          height: radius * 1.1,
        ),
        Paint()..color = color,
      )
      ..restore();
  }
}
