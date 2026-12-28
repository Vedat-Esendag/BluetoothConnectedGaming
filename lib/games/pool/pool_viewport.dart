import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';
import 'package:flutter/painting.dart' show EdgeInsets, Offset, Rect, Size;

/// Maps between table space and the screen (ADR-0008's render boundary).
///
/// The only place that knows how the table sits on the screen. On a portrait
/// screen it stands upright with the head end at the bottom, so the break is
/// played up the phone; on a landscape one it lies flat. Drawing, aiming and
/// placing the cue ball all go through here and therefore always agree.
class PoolViewport {
  /// Fits the table and its rails into [size], leaving [insets] free for
  /// controls.
  PoolViewport(Size size, {EdgeInsets insets = EdgeInsets.zero})
    : this._(
        insets.deflateRect(Offset.zero & size),
        isUpright: size.height > size.width,
      );

  PoolViewport._(Rect space, {required this.isUpright})
    : _center = space.center,
      scale = math.max(
        0,
        math.min(
          (isUpright ? space.height : space.width) /
              (2 * (PoolTable.halfWidth + _railWidth)),
          (isUpright ? space.width : space.height) /
              (2 * (PoolTable.halfHeight + _railWidth)),
        ),
      );

  /// How far the wooden rails reach beyond the playing surface.
  static const double _railWidth = 1.3;

  final Offset _center;

  /// Whether the long side of the table runs up the screen.
  final bool isUpright;

  /// Screen pixels per table unit.
  final double scale;

  /// The screen position of the table point ([x], [y]).
  Offset toScreen(double x, double y) =>
      _center + (isUpright ? Offset(-y, -x) : Offset(x, -y)) * scale;

  /// The table point under the screen position [point].
  (double, double) toTable(Offset point) {
    if (scale == 0) return (0, 0);
    final (dx, dy) = directionToTable(point - _center);
    return (dx / scale, dy / scale);
  }

  /// Turns a screen-space vector to face the same way in table space, keeping
  /// its length in pixels.
  (double, double) directionToTable(Offset vector) =>
      isUpright ? (-vector.dy, -vector.dx) : (vector.dx, -vector.dy);
}
