import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_rules_engine.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_snapshot.dart';

/// Where the cue points when a turn starts: at the nearest ball the player to
/// shoot may hit, preferring one that nothing is in front of.
double openingAim(PoolSnapshot snapshot, PoolGameState state) {
  final cue = snapshot.balls.first;
  final wanted = state.remainingFor(state.currentPlayer);
  double distanceTo(BallSnapshot ball) =>
      Offset(ball.x - cue.x, ball.y - cue.y).distance;
  double angleTo(BallSnapshot ball) =>
      math.atan2(ball.y - cue.y, ball.x - cue.x);

  final targets = snapshot.balls
      .skip(1)
      .where(
        (ball) =>
            !ball.pocketed &&
            (wanted?.contains(ball.id) ?? ball.id != PoolRulesEngine.eightBall),
      )
      .toList();
  if (targets.isEmpty) return 0;
  targets.sort((a, b) => distanceTo(a).compareTo(distanceTo(b)));
  return angleTo(
    targets.firstWhere(
      (ball) => AimPreview.trace(snapshot, angleTo(ball))?.targetId == ball.id,
      orElse: () => targets.first,
    ),
  );
}

/// Where the cue points after the player touches ([x], [y]). Touching a ball
/// points at its middle, because a finger cannot.
double aimAt(PoolSnapshot snapshot, double x, double y) {
  const reach = PoolTable.ballRadius * 2.5;
  final cue = snapshot.balls.first;
  final touch = Offset(x, y);
  var target = touch;
  var nearest = reach;
  for (final ball in snapshot.balls.skip(1)) {
    final center = Offset(ball.x, ball.y);
    final distance = (center - touch).distance;
    if (ball.pocketed || distance >= nearest) continue;
    nearest = distance;
    target = center;
  }
  return math.atan2(target.dy - cue.y, target.dx - cue.x);
}

/// How far to turn the cue for a finger that moved from [from] to [to] in
/// [elapsed], all in screen pixels round the cue ball at [pivot].
///
/// The cue follows the finger round the ball, and up to six times more finely
/// the slower the finger goes: a quick sweep changes the shot and a slow one
/// corrects it by hundredths of a degree. Turning anticlockwise is positive,
/// as on the table.
double turnFromDrag({
  required Offset pivot,
  required Offset from,
  required Offset to,
  required Duration elapsed,
}) {
  // Close to the ball a small slip would swing the cue wildly, so nowhere
  // counts as nearer than this.
  const shortestLever = 140.0;
  const finest = 1 / 6;
  const fullSpeed = 500.0; // pixels a second

  final lever = from - pivot;
  final moved = to - from;
  if (moved == Offset.zero || lever == Offset.zero) return 0;
  final around = (lever.dx * moved.dy - lever.dy * moved.dx) / lever.distance;
  final seconds = math.max(elapsed.inMicroseconds / 1e6, 1 / 240);
  final pace = (moved.distance / seconds / fullSpeed).clamp(0.0, 1.0);
  final gain = finest + (1 - finest) * pace;
  // The screen's y axis points down.
  return -around / math.max(lever.distance, shortestLever) * gain;
}
