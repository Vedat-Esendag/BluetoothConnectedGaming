import 'package:flutter/foundation.dart' show immutable;

/// Something on the table that a player would hear.
enum PoolTableEventKind {
  /// The cue strikes the cue ball.
  cueStrike,

  /// Two balls meet.
  ballHit,

  /// A ball meets a cushion.
  cushionHit,

  /// A ball drops into a pocket.
  ballDrop,
}

/// One such moment. Raised on both phones in a match, as each shows it.
@immutable
class PoolTableEvent {
  const PoolTableEvent(this.kind, this.strength);

  final PoolTableEventKind kind;

  /// From 0 for barely audible to 1 for as hard as it gets.
  final double strength;

  @override
  bool operator ==(Object other) =>
      other is PoolTableEvent &&
      other.kind == kind &&
      other.strength == strength;

  @override
  int get hashCode => Object.hash(kind, strength);

  @override
  String toString() => 'PoolTableEvent($kind, $strength)';
}
