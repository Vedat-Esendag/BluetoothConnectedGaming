import 'package:bluetooth_connected_gaming/games/pool/pool_art.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:flutter/material.dart';

/// A picture of the cue ball on which the player picks where to strike it: high
/// for follow, low for draw, either side for spin off the cushions.
class PoolTipControl extends StatelessWidget {
  const PoolTipControl({
    required this.tip,
    required this.onChanged,
    this.art,
    super.key,
  });

  /// Its width and height.
  static const double diameter = 52;
  static const double _dotDiameter = 13;

  /// The strike point: x from -1 (left) to 1 (right), y from -1 (bottom) to 1
  /// (top).
  final Offset tip;

  final ValueChanged<Offset> onChanged;

  /// Draws the ball. Without it only a white disc shows.
  final PoolArt? art;

  void _choose(Offset position) {
    const reach = (diameter - _dotDiameter) / 2;
    final fromCenter = position - const Offset(diameter / 2, diameter / 2);
    final chosen = Offset(fromCenter.dx, -fromCenter.dy) / reach;
    onChanged(chosen.distance <= 1 ? chosen : chosen / chosen.distance);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Where to strike the cue ball. Double tap for the centre.',
      onTap: () => onChanged(Offset.zero),
      child: GestureDetector(
        onPanDown: (details) => _choose(details.localPosition),
        onPanUpdate: (details) => _choose(details.localPosition),
        child: CustomPaint(
          painter: _CueBallPainter(art),
          child: Container(
            width: diameter,
            height: diameter,
            alignment: Alignment(tip.dx, -tip.dy),
            child: Container(
              width: _dotDiameter,
              height: _dotDiameter,
              decoration: const BoxDecoration(
                color: NearPlayColors.accent,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CueBallPainter extends CustomPainter {
  const _CueBallPainter(this.art);

  final PoolArt? art;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final art = this.art;
    if (art == null) {
      canvas.drawCircle(center, radius, Paint()..color = Colors.white);
      return;
    }
    art
      ..paintBallShadow(canvas, center, radius * 0.9)
      ..paintBall(canvas, 0, center, radius);
  }

  @override
  bool shouldRepaint(_CueBallPainter oldDelegate) => oldDelegate.art != art;
}
