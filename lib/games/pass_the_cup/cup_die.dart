import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_hand.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:flutter/material.dart';

/// One die, or a blank one while its [face] is hidden.
///
/// Plain on purpose: this file is all that a realistic die has to replace.
class CupDie extends StatelessWidget {
  const CupDie({
    required this.face,
    this.selected = false,
    this.onTap,
    super.key,
  });

  /// 1 to 6, or null while hidden.
  final int? face;

  /// Whether it is picked for a re-roll.
  final bool selected;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final face = this.face;
    return Semantics(
      label: face == null ? 'Hidden die' : 'Die showing ${cupFaceName(face)}',
      button: onTap != null,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        child: AspectRatio(
          aspectRatio: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: face == null
                  ? NearPlayColors.surfaceRaised
                  : NearPlayColors.cueBall,
              borderRadius: NearPlayRadius.chipBorder,
              border: Border.all(
                color: selected ? NearPlayColors.brass : NearPlayColors.border,
                width: selected ? 4 : 1,
              ),
            ),
            child: face == null
                ? null
                : CustomPaint(painter: _PipPainter(face)),
          ),
        ),
      ),
    );
  }
}

class _PipPainter extends CustomPainter {
  const _PipPainter(this.face);

  final int face;

  static const double _near = 0.26;
  static const double _far = 1 - _near;

  /// Pip centres as fractions of the die.
  static List<Offset> _pips(int face) => <Offset>[
    if (face.isOdd) const Offset(0.5, 0.5),
    if (face >= 2) ...const <Offset>[Offset(_near, _near), Offset(_far, _far)],
    if (face >= 4) ...const <Offset>[Offset(_far, _near), Offset(_near, _far)],
    if (face == 6) ...const <Offset>[Offset(_near, 0.5), Offset(_far, 0.5)],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = NearPlayColors.ballEight;
    for (final pip in _pips(face)) {
      canvas.drawCircle(
        Offset(pip.dx * size.width, pip.dy * size.height),
        size.width * 0.09,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_PipPainter oldDelegate) => oldDelegate.face != face;
}
