import 'package:flutter/foundation.dart' show immutable;

/// A single shot input: the direction and strength of a cue strike.
///
/// A plain-Dart value type with no Flame/forge2d dependency, so it can later be
/// serialized into a `PeerMessage` `input` payload unchanged (see ADR-0008).
/// The simulation interprets these values; the command itself carries no
/// physics or session state.
@immutable
class ShotCommand {
  const ShotCommand({
    required this.angle,
    required this.power,
    this.side = 0,
    this.height = 0,
  });

  /// The softest strike that counts as a shot. The host ignores anything
  /// weaker, which would only cost the shooter a foul for hitting nothing.
  static const double minPower = 0.02;

  /// Aim direction in radians.
  final double angle;

  /// Strike strength, normalised to the range 0..1.
  final double power;

  /// Where the tip meets the cue ball, as seen by the shooter: -1 is as far
  /// left as it can strike without miscuing, 0 the centre, 1 as far right.
  final double side;

  /// As [side], from -1 at the bottom (draw) to 1 at the top (follow).
  final double height;

  /// This shot struck at a different point on the cue ball.
  ShotCommand struckAt({required double side, required double height}) =>
      ShotCommand(angle: angle, power: power, side: side, height: height);

  @override
  bool operator ==(Object other) =>
      other is ShotCommand &&
      other.angle == angle &&
      other.power == power &&
      other.side == side &&
      other.height == height;

  @override
  int get hashCode => Object.hash(angle, power, side, height);

  @override
  String toString() =>
      'ShotCommand(angle: $angle, power: $power, side: $side, height: $height)';
}
