import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';

/// The part of a full pull that means "no shot": a stray touch never fires, and
/// pushing the cue home again cancels.
const double pullDeadZone = 0.08;

/// The shot power for drawing the cue back by [pull], a share of the full
/// distance, or 0 while that is too little to be meant.
///
/// Power grows with the square of the pull, which leaves most of its length for
/// fine control of soft shots.
double powerFromPull(double pull) {
  if (pull < pullDeadZone) return 0;
  final beyond = (pull.clamp(0.0, 1.0) - pullDeadZone) / (1 - pullDeadZone);
  return ShotCommand.minPower + (1 - ShotCommand.minPower) * beyond * beyond;
}
