import 'dart:ui';

import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:flutter/material.dart';

/// A pane of frosted glass for something that floats over a picture or a game.
///
/// Only for floating controls and sheets, as Apple's guidelines ask. Rows and
/// buttons inside one are plain.
class Glass extends StatelessWidget {
  const Glass({
    required this.child,
    required this.borderRadius,
    this.color = NearPlayColors.glass,
    super.key,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final Color color;

  static const double _blur = 18;

  /// Makes the colours behind the glass 1.7 times as strong, keeping their
  /// brightness.
  static const ColorFilter _vivid = ColorFilter.matrix(<double>[
    1.551, -0.501, -0.051, 0, 0, //
    -0.149, 1.199, -0.051, 0, 0, //
    -0.149, -0.501, 1.649, 0, 0, //
    0, 0, 0, 1, 0, //
  ]);

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x1F000000), blurRadius: 14),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.compose(
            outer: _vivid,
            inner: ImageFilter.blur(sigmaX: _blur, sigmaY: _blur),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: borderRadius,
              border: Border.all(color: NearPlayColors.glassEdge, width: 0.5),
            ),
            child: Material(type: MaterialType.transparency, child: child),
          ),
        ),
      ),
    );
  }
}

/// A round glass button holding one icon.
class GlassButton extends StatelessWidget {
  const GlassButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    super.key,
  });

  /// Its width and height, a comfortable size to tap.
  static const double size = 48;

  final IconData icon;

  /// What the button does, for VoiceOver.
  final String label;

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Glass(
      borderRadius: BorderRadius.circular(size / 2),
      child: IconButton(
        onPressed: onPressed,
        tooltip: label,
        constraints: const BoxConstraints.tightFor(width: size, height: size),
        icon: Icon(icon, size: 22, color: NearPlayColors.textPrimary),
      ),
    );
  }
}
