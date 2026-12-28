import 'package:bluetooth_connected_gaming/games/pool/pool_art.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:flutter/material.dart';

/// A picture of the cue ball on which the player picks where to strike it: high
/// for follow, low for draw, either side for spin off the cushions.
///
/// While it is held, a large copy stands above the finger, which would
/// otherwise hide the very spot being chosen.
class PoolTipControl extends StatefulWidget {
  const PoolTipControl({
    required this.tip,
    required this.onChanged,
    this.art,
    super.key,
  });

  /// Its width and height.
  static const double diameter = 52;

  /// The width and height of the copy shown while it is held.
  static const double enlargedDiameter = 148;

  /// The strike point: x from -1 (left) to 1 (right), y from -1 (bottom) to 1
  /// (top).
  final Offset tip;

  final ValueChanged<Offset> onChanged;

  /// Draws the ball. Without it only a white disc shows.
  final PoolArt? art;

  @override
  State<PoolTipControl> createState() => _PoolTipControlState();
}

class _PoolTipControlState extends State<PoolTipControl> {
  final OverlayPortalController _enlarged = OverlayPortalController();
  final LayerLink _link = LayerLink();

  /// Where the finger has taken the tip, before it is held to the ball.
  Offset _reached = Offset.zero;

  static double _reach(double diameter) =>
      (diameter - _CueBall.dotDiameter(diameter)) / 2;

  void _start(DragDownDetails details) {
    const middle = Offset(
      PoolTipControl.diameter / 2,
      PoolTipControl.diameter / 2,
    );
    _reached = Offset.zero;
    _move(details.localPosition - middle, _reach(PoolTipControl.diameter));
    _enlarged.show();
  }

  /// Moves the tip by [distance] on a ball where [reach] takes it to the edge.
  void _move(Offset distance, double reach) {
    final to = _reached + Offset(distance.dx, -distance.dy) / reach;
    _reached = to.distance <= 1 ? to : to / to.distance;
    widget.onChanged(_reached);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Where to strike the cue ball. Double tap for the centre.',
      onTap: () => widget.onChanged(Offset.zero),
      child: GestureDetector(
        onPanDown: _start,
        // At the scale of the large copy, so the tip follows the finger there.
        onPanUpdate: (details) =>
            _move(details.delta, _reach(PoolTipControl.enlargedDiameter)),
        onPanEnd: (_) => _enlarged.hide(),
        onPanCancel: _enlarged.hide,
        child: CompositedTransformTarget(
          link: _link,
          child: OverlayPortal(
            controller: _enlarged,
            overlayChildBuilder: (context) => CompositedTransformFollower(
              link: _link,
              targetAnchor: Alignment.topRight,
              followerAnchor: Alignment.bottomRight,
              offset: const Offset(0, -NearPlaySpacing.xl),
              child: Align(
                alignment: Alignment.bottomRight,
                child: IgnorePointer(
                  child: _CueBall(
                    diameter: PoolTipControl.enlargedDiameter,
                    tip: widget.tip,
                    art: widget.art,
                  ),
                ),
              ),
            ),
            child: _CueBall(
              diameter: PoolTipControl.diameter,
              tip: widget.tip,
              art: widget.art,
            ),
          ),
        ),
      ),
    );
  }
}

/// The cue ball with a dot where the tip will meet it.
class _CueBall extends StatelessWidget {
  const _CueBall({
    required this.diameter,
    required this.tip,
    required this.art,
  });

  static double dotDiameter(double diameter) => diameter / 4;

  final double diameter;
  final Offset tip;
  final PoolArt? art;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _CueBallPainter(art),
      child: Container(
        width: diameter,
        height: diameter,
        alignment: Alignment(tip.dx, -tip.dy),
        child: Container(
          width: dotDiameter(diameter),
          height: dotDiameter(diameter),
          decoration: const BoxDecoration(
            color: NearPlayColors.accent,
            shape: BoxShape.circle,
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
