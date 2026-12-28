import 'package:flutter/foundation.dart';

/// Something on the table a player should hear or feel.
enum PoolTableEventKind { cueStrike, ballHit, cushionHit, ballDrop }

/// One [kind] of contact, and how hard it was from 0 to 1.
@immutable
class PoolTableEvent {
  const PoolTableEvent(this.kind, this.strength);

  final PoolTableEventKind kind;
  final double strength;
}
