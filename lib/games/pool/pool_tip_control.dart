import 'package:flutter/material.dart';

/// A picture of the cue ball on which the player picks where to strike it: high
/// for follow, low for draw, either side for spin off the cushions.
class PoolTipControl extends StatelessWidget {
  const PoolTipControl({required this.tip, required this.onChanged, super.key});

  static const double _diameter = 64;
  static const double _dotDiameter = 14;

  /// The strike point: x from -1 (left) to 1 (right), y from -1 (bottom) to 1
  /// (top).
  final Offset tip;

  final ValueChanged<Offset> onChanged;

  void _choose(Offset position) {
    const reach = (_diameter - _dotDiameter) / 2;
    final fromCenter = position - const Offset(_diameter / 2, _diameter / 2);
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
        child: Container(
          width: _diameter,
          height: _diameter,
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
          ),
          alignment: Alignment(tip.dx, -tip.dy),
          child: Container(
            width: _dotDiameter,
            height: _dotDiameter,
            decoration: const BoxDecoration(
              color: Colors.red,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }
}
