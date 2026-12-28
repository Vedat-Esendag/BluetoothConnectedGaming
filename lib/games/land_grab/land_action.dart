import 'package:bluetooth_connected_gaming/games/land_grab/land_loop.dart';

/// Something a player asks to do. The match decides whether it is allowed.
sealed class LandAction {
  const LandAction();
}

/// Ready for the next round, or for a rematch.
class Ready extends LandAction {
  const Ready();
}

/// Done drawing. Says nothing about the drawing itself.
class LockIn extends LandAction {
  const LockIn();
}

/// Hand over the locked-in loop, now that the other player's is locked in too.
class ShowLoop extends LandAction {
  const ShowLoop(this.loop);

  /// Null if nothing was drawn in time.
  final LandLoop? loop;
}
