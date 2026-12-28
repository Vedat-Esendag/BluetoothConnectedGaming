import 'package:bluetooth_connected_gaming/games/land_grab/land_loop.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_map.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_result.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_seat.dart';

/// What the match is waiting for. Every phase ends once both players have done
/// their part.
enum LandPhase {
  /// Both must say they are ready, so nobody's clock starts early.
  lobby,

  /// Both draw a loop and lock it in. Locking in sends no drawing.
  drawing,

  /// Both loops are locked in, so each phone now hands its loop over.
  opening,

  /// Both loops are shown and scored, until both are ready to go on.
  reveal,
}

/// Everything one player is allowed to know, and nothing else (ADR-0014).
///
/// Both screens are drawn from a view, the host's included.
class LandView {
  const LandView({
    required this.viewer,
    required this.step,
    required this.phase,
    required this.round,
    required this.hostCoins,
    required this.guestCoins,
    this.map,
    this.hostLoop,
    this.guestLoop,
    this.isDone = false,
    this.friendIsDone = false,
  });

  /// Rounds in a match.
  static const int rounds = 5;

  /// Whose view this is.
  final LandSeat viewer;

  /// Counts phases. An action names the step it answers, so one sent too late
  /// cannot land on a later round.
  final int step;

  final LandPhase phase;

  /// The current round, from 0.
  final int round;

  /// Coins won so far, this round's included once it is revealed.
  final int hostCoins;
  final int guestCoins;

  /// This round's map, or null before the first round.
  final LandMap? map;

  /// The loops, given only at the reveal. Still null for a player who drew
  /// nothing in time.
  final LandLoop? hostLoop;
  final LandLoop? guestLoop;

  /// Whether [viewer] has done their part of this phase.
  final bool isDone;

  /// Whether the other player has done theirs.
  final bool friendIsDone;

  int coinsOf(LandSeat seat) => seat == LandSeat.host ? hostCoins : guestCoins;

  LandLoop? loopOf(LandSeat seat) =>
      seat == LandSeat.host ? hostLoop : guestLoop;

  /// Who took what this round. Null until the reveal.
  LandResult? get result {
    final map = this.map;
    if (phase != LandPhase.reveal || map == null) return null;
    return LandResult(map, hostLoop: hostLoop, guestLoop: guestLoop);
  }

  /// Whether this is the reveal of the last round.
  bool get isOver => phase == LandPhase.reveal && round == rounds - 1;

  /// The winner, once the match is over. Null if it is a draw.
  LandSeat? get winner => !isOver || hostCoins == guestCoins
      ? null
      : hostCoins > guestCoins
      ? LandSeat.host
      : LandSeat.guest;
}
