import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/games/pool/pool_input.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_tip_control.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:bluetooth_connected_gaming/shell/widgets/glass.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// The bar the player pulls to shoot. Pulling its handle left draws the cue
/// back, letting go shoots, and pushing it home again cancels.
///
/// At rest it carries [text] instead of the power. With nothing to pull and
/// nothing to say it fades away.
class PoolPowerControl extends StatefulWidget {
  const PoolPowerControl({
    required this.enabled,
    required this.onPull,
    required this.onRelease,
    required this.onCancel,
    this.text,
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

  @override
  State<PoolPowerControl> createState() => _PoolPowerControlState();
}

class _PoolPowerControlState extends State<PoolPowerControl> {
  /// How far the finger has gone from where it landed, or null when it is up.
  double? _pulled;
  double _power = 0;

  /// How far a full-power pull goes on a bar this wide: most of it, but never
  /// so far that the handle leaves it.
  static double _fullPull(double width) =>
      math.min(width * 0.8, width - PoolPowerControl.height);

  /// Keeps three lines clear of the round ends.
  static const double _textMargin = 5;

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
      _power = powerFromPull(_pulled! / _fullPull(width));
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
    return AnimatedOpacity(
      opacity: widget.enabled || widget.text != null ? 1 : 0,
      duration: const Duration(milliseconds: 240),
      child: LayoutBuilder(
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
              child: Glass(
                color: NearPlayColors.scrim,
                borderRadius: BorderRadius.circular(
                  PoolPowerControl.height / 2,
                ),
                child: SizedBox(
                  height: PoolPowerControl.height,
                  child: _track(constraints.maxWidth),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _track(double width) {
    final pulled = (_pulled ?? 0).clamp(0.0, _fullPull(width));
    final power = _power > 0 ? '${(_power * 100).round()}%' : null;
    // Past halfway there is more room behind the handle than ahead of it.
    final isBehind = pulled > width / 2;
    return Stack(
      children: <Widget>[
        // From behind the handle to the end the pull started at.
        if (pulled > 0)
          Positioned(
            top: 0,
            bottom: 0,
            right: 0,
            width: pulled + PoolPowerControl.height,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                color: NearPlayColors.accent,
                borderRadius: BorderRadius.all(
                  Radius.circular(PoolPowerControl.height / 2),
                ),
              ),
            ),
          ),
        if (power ?? widget.text case final text?)
          Positioned(
            top: _textMargin,
            bottom: _textMargin,
            left: NearPlaySpacing.lg,
            right: widget.enabled && !isBehind
                ? pulled + PoolPowerControl.height + NearPlaySpacing.xs
                : NearPlaySpacing.lg,
            child: _Text(
              text,
              alignment: isBehind
                  ? Alignment.centerRight
                  : Alignment.centerLeft,
            ),
          ),
        if (widget.enabled)
          Positioned(top: 0, right: pulled, child: const _Handle()),
      ],
    );
  }
}

/// What the finger pulls, pointing the way it goes.
class _Handle extends StatelessWidget {
  const _Handle();

  static const double _margin = 4;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(_margin),
      width: PoolPowerControl.height - 2 * _margin,
      height: PoolPowerControl.height - 2 * _margin,
      decoration: const BoxDecoration(
        color: NearPlayColors.canvas,
        shape: BoxShape.circle,
        boxShadow: <BoxShadow>[
          BoxShadow(color: Color(0x40000000), blurRadius: 6),
        ],
      ),
      child: const Icon(
        Icons.keyboard_double_arrow_left_rounded,
        size: 24,
        color: NearPlayColors.accent,
      ),
    );
  }
}

class _Text extends StatelessWidget {
  const _Text(this.text, {required this.alignment});

  /// Lines wrap at the room there is, within these.
  static const double _narrowest = 180;
  static const double _widest = 230;

  final String text;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: Semantics(
        liveRegion: true,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.15,
          child: LayoutBuilder(
            // A long name makes the text smaller rather than cutting it short.
            builder: (context, constraints) => FittedBox(
              fit: BoxFit.scaleDown,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth.clamp(_narrowest, _widest),
                ),
                child: Text(
                  text,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: NearPlayText.detail.copyWith(
                    color: NearPlayColors.onScrim,
                    height: 1.2,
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
    );
  }
}
