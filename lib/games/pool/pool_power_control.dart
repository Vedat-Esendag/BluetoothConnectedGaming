import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/games/pool/pool_art.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_input.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_tip_control.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// The bar the player pulls to shoot. Pulling left draws the cue back from the
/// ball beside it, letting go shoots, and pushing it home again cancels.
///
/// While the cue is at rest it carries [text] instead of the power.
class PoolPowerControl extends StatefulWidget {
  const PoolPowerControl({
    required this.enabled,
    required this.onPull,
    required this.onRelease,
    required this.onCancel,
    this.text,
    this.art,
    super.key,
  });

  static const double height = PoolTipControl.diameter;

  /// Whether the player may shoot.
  final bool enabled;

  /// Called with the shot power, from 0 to 1, as the cue is drawn back.
  final ValueChanged<double> onPull;

  /// Called when the cue is let go.
  final VoidCallback onRelease;

  /// Called when the system takes the finger away, by a phone call say.
  final VoidCallback onCancel;

  /// What to say while the cue is at rest.
  final String? text;

  /// Draws the cue. Without it only the bar shows.
  final PoolArt? art;

  @override
  State<PoolPowerControl> createState() => _PoolPowerControlState();
}

class _PoolPowerControlState extends State<PoolPowerControl> {
  /// How far the finger has gone from where it landed, or null when it is up.
  double? _pulled;
  double _power = 0;

  @override
  void didUpdateWidget(PoolPowerControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _rest();
  }

  void _rest() {
    _pulled = null;
    _power = 0;
  }

  void _onPull(DragUpdateDetails details, double width) {
    final pulled = _pulled;
    if (pulled == null) return;
    setState(() {
      _pulled = pulled - details.delta.dx;
      _power = powerFromPull(_pulled! / (width * 0.8));
    });
    widget.onPull(_power);
  }

  void _onEnd() {
    if (_pulled == null) return;
    setState(_rest);
    widget.onRelease();
  }

  void _onCancel() {
    if (_pulled == null) return;
    setState(_rest);
    widget.onCancel();
  }

  @override
  Widget build(BuildContext context) {
    final text = _power > 0 ? '${(_power * 100).round()}%' : widget.text;
    return LayoutBuilder(
      builder: (context, constraints) => Semantics(
        label: 'Shot power. Pull left and let go to shoot.',
        enabled: widget.enabled,
        child: Listener(
          // A drag the system interrupts still ends in onHorizontalDragEnd.
          onPointerCancel: (_) => _onCancel(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragStart: widget.enabled ? (_) => _pulled = 0 : null,
            onHorizontalDragUpdate: widget.enabled
                ? (details) => _onPull(details, constraints.maxWidth)
                : null,
            onHorizontalDragEnd: widget.enabled ? (_) => _onEnd() : null,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(PoolPowerControl.height / 2),
              child: ColoredBox(
                color: NearPlayColors.scrim,
                child: CustomPaint(
                  painter: _CuePainter(
                    art: widget.art,
                    power: _power,
                    enabled: widget.enabled,
                  ),
                  child: SizedBox(
                    height: PoolPowerControl.height,
                    width: double.infinity,
                    child: text == null ? null : _Text(text),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Text extends StatelessWidget {
  const _Text(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: NearPlaySpacing.lg),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          height: PoolPowerControl.height - _CuePainter.lane,
          child: Align(
            alignment: Alignment.bottomLeft,
            child: Semantics(
              liveRegion: true,
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.15,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 270),
                    child: Text(
                      text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: NearPlayText.detail.copyWith(
                        color: NearPlayColors.onScrim,
                        height: 1.15,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The cue along the bottom of the bar, drawn back by the power.
class _CuePainter extends CustomPainter {
  const _CuePainter({
    required this.art,
    required this.power,
    required this.enabled,
  });

  /// The height kept clear of text.
  static const double lane = 18;

  final PoolArt? art;
  final double power;
  final bool enabled;

  @override
  void paint(Canvas canvas, Size size) {
    if (!enabled) return;
    final y = size.height - lane / 2 - 1;
    // The square root undoes the power curve, so the cue follows the finger.
    final pulled = math.sqrt(power) * size.width * 0.8;
    art?.paintCue(
      canvas,
      Offset(size.width - 14 - pulled, y),
      math.pi,
      size.width / 12,
    );
  }

  @override
  bool shouldRepaint(_CuePainter oldDelegate) =>
      oldDelegate.art != art ||
      oldDelegate.power != power ||
      oldDelegate.enabled != enabled;
}
