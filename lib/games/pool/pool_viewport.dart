import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';

/// Maps between table space and the screen (ADR-0008's render boundary).
///
/// The only place that knows how the table sits on the screen. On a portrait
/// screen it stands upright with the head end at the bottom, so the break is
/// played up the phone; on a landscape one it lies flat. Drawing, aiming and
/// placing the cue ball all go through here and therefore always agree.
class PoolViewport {
  PoolViewport(Size size, {double margin = 24})
    : _center = Offset(size.width / 2, size.height / 2),
      isUpright = size.height > size.width,
      scale = math.max(
        0,
        math.min(
          (size.longestSide - margin) / (2 * PoolTable.halfWidth),
          (size.shortestSide - margin) / (2 * PoolTable.halfHeight),
        ),
      );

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
