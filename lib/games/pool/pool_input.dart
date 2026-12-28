import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:bluetooth_connected_gaming/games/pool/pool_viewport.dart';
import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';

/// The part of a full drag that means "no shot": a stray touch never fires, and
/// dragging back to where you started cancels.
const double aimDeadZone = 0.12;

/// Translates a slingshot drag gesture into a [ShotCommand], or null while the
/// drag is too short to be meant.
///
/// The player drags away from the cue ball and releases; the ball is shot in the
/// *opposite* direction (like a slingshot). [dragDelta] is in screen space and
/// [viewport] turns it into the table's. Power grows with the square of the
/// drag, which leaves most of its length for fine control of soft shots.
ShotCommand? shotFromDrag(
  Offset dragDelta, {
  required PoolViewport viewport,
  required double maxDragDistance,
}) {
  final pull = (dragDelta.distance / maxDragDistance).clamp(0.0, 1.0);
  if (pull < aimDeadZone) return null;
  final beyondDeadZone = (pull - aimDeadZone) / (1 - aimDeadZone);
  const range = 1 - ShotCommand.minPower;
  final (dx, dy) = viewport.directionToTable(dragDelta);
  return ShotCommand(
    angle: math.atan2(-dy, -dx),
    power: ShotCommand.minPower + range * beyondDeadZone * beyondDeadZone,
  );
}
