import 'dart:math';

import 'package:bluetooth_connected_gaming/games/land_grab/land_loop.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_map.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:flutter/material.dart';

/// The map with its treasures and loops, and the finger that draws on it.
///
/// This is all of the game's artwork. It knows nothing of rounds or rules, so
/// a new look replaces this file alone.
class LandBoard extends StatefulWidget {
  const LandBoard({
    required this.map,
    this.stroke = const <Point<int>>[],
    this.myLoop,
    this.friendLoop,
    this.mine = const <int>{},
    this.theirs = const <int>{},
    this.onStroke,
    super.key,
  });

  /// The colour of this player's loop and treasures.
  static const Color myColor = NearPlayColors.brass;

  /// The colour of the other player's.
  static const Color friendColor = NearPlayColors.pending;

  final LandMap map;

  /// The line being drawn right now.
  final List<Point<int>> stroke;

  final LandLoop? myLoop;
  final LandLoop? friendLoop;

  /// Positions in the map's list of the treasures each player has.
  final Set<int> mine;
  final Set<int> theirs;

  /// Called with the whole line so far, in map units, as the finger moves, and
  /// once more when it lifts. Null while drawing is not allowed.
  final void Function(List<Point<int>> stroke, {required bool finished})?
  onStroke;

  @override
  State<LandBoard> createState() => _LandBoardState();
}

class _LandBoardState extends State<LandBoard> {
  int? _pointer;
  List<Point<int>> _points = <Point<int>>[];

  void _start(PointerDownEvent event, double scale) {
    // One finger draws; a palm on the glass must not bend the line.
    if (_pointer != null || widget.onStroke == null) return;
    _pointer = event.pointer;
    _points = <Point<int>>[];
    _extend(event, scale);
  }

  /// Whether [event] is the drawing finger's. A finger still down when the
  /// round ends goes on reporting to a board that is gone.
  bool _draws(PointerEvent event) => mounted && event.pointer == _pointer;

  void _extend(PointerEvent event, double scale) {
    if (!_draws(event)) return;
    final at = event.localPosition / scale;
    final point = Point<int>(
      at.dx.round().clamp(0, LandMap.width),
      at.dy.round().clamp(0, LandMap.height),
    );
    if (_points.isEmpty || _points.last != point) _points.add(point);
    widget.onStroke?.call(_points, finished: false);
  }

  void _finish(PointerEvent event) {
    if (!_draws(event)) return;
    _pointer = null;
    widget.onStroke?.call(_points, finished: true);
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AspectRatio(
        aspectRatio: LandMap.width / LandMap.height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scale = constraints.maxWidth / LandMap.width;
            return Semantics(
              label: 'Treasure map',
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (event) => _start(event, scale),
                onPointerMove: (event) => _extend(event, scale),
                onPointerUp: _finish,
                onPointerCancel: _finish,
                child: CustomPaint(
                  painter: _BoardPainter(widget),
                  size: Size.infinite,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _BoardPainter extends CustomPainter {
  const _BoardPainter(this.board);

  final LandBoard board;

  static const double _lineWidth = 4;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..clipRRect(
        RRect.fromRectAndRadius(Offset.zero & size, NearPlayRadius.md),
      )
      ..drawPaint(Paint()..color = NearPlayColors.felt)
      ..scale(size.width / LandMap.width);
    _drawLoop(canvas, board.friendLoop, LandBoard.friendColor);
    _drawLoop(canvas, board.myLoop, LandBoard.myColor);
    if (board.stroke.isNotEmpty) {
      canvas.drawPath(
        Path()..addPolygon(_offsets(board.stroke), false),
        _line(LandBoard.myColor),
      );
    }
    for (final (i, treasure) in board.map.treasures.indexed) {
      _drawTreasure(
        canvas,
        treasure,
        board.mine.contains(i)
            ? LandBoard.myColor
            : board.theirs.contains(i)
            ? LandBoard.friendColor
            : NearPlayColors.textSecondary,
      );
    }
  }

  void _drawLoop(Canvas canvas, LandLoop? loop, Color color) {
    if (loop == null) return;
    final path = Path()..addPolygon(_offsets(loop.points), true);
    canvas
      ..drawPath(path, Paint()..color = color.withValues(alpha: 0.2))
      ..drawPath(path, _line(color));
  }

  void _drawTreasure(Canvas canvas, Treasure treasure, Color color) {
    final at = Offset(treasure.at.x.toDouble(), treasure.at.y.toDouble());
    canvas.drawCircle(at, 9 + 2.0 * treasure.coins, Paint()..color = color);
    final label = TextPainter(
      text: TextSpan(
        text: '${treasure.coins}',
        style: NearPlayText.label.copyWith(color: NearPlayColors.onBrass),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label
      ..paint(canvas, at - label.size.center(Offset.zero))
      ..dispose();
  }

  static List<Offset> _offsets(List<Point<int>> points) => <Offset>[
    for (final point in points) Offset(point.x.toDouble(), point.y.toDouble()),
  ];

  static Paint _line(Color color) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = _lineWidth
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  // The stroke grows in place, so an old painter cannot tell what changed.
  @override
  bool shouldRepaint(_BoardPainter oldDelegate) => true;
}
