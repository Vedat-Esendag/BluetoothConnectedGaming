import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_hand.dart';

/// The two players, named after the device they play on.
enum CupSeat {
  host,
  guest;

  CupSeat get other => this == host ? guest : host;
}

/// What the match is waiting for.
enum CupPhase {
  /// The active player has the cup and must claim a hand.
  holding,

  /// The active player must believe the claim or call it a lie.
  answering,

  /// The cup is up after the active player called. Both players must be ready
  /// before play goes on, so that neither misses the dice.
  reveal,
}

/// Everything one player is allowed to know, and nothing else (ADR-0014).
///
/// Both screens are drawn from a view, the host's included, and a view is all
/// that ever crosses the link.
class CupView {
  const CupView({
    required this.viewer,
    required this.step,
    required this.phase,
    required this.active,
    required this.hostLives,
    required this.guestLives,
    required this.claim,
    required this.rerolled,
    required this.dice,
    this.isReady = false,
  });

  /// Lives each player starts a match with.
  static const int startingLives = 3;

  /// Whether [viewer] may see the dice: whoever holds the cup, the player who
  /// just passed it (they know what they passed), and everyone at the reveal.
  static bool showsDice({
    required CupSeat viewer,
    required CupPhase phase,
    required CupSeat active,
  }) => switch (phase) {
    CupPhase.holding => viewer == active,
    CupPhase.answering => viewer != active,
    CupPhase.reveal => true,
  };

  /// Whose view this is.
  final CupSeat viewer;

  /// Counts accepted actions. An action names the step it answers, so one sent
  /// too late cannot land on a later turn.
  final int step;

  final CupPhase phase;
  final CupSeat active;
  final int hostLives;
  final int guestLives;

  /// The claim to believe or beat, or null when a round opens.
  final CupHand? claim;

  /// How many dice were re-rolled this turn. Both players see it.
  final int rerolled;

  /// The dice, or null while they are hidden from [viewer].
  final List<int>? dice;

  /// Whether [viewer] is ready to go on from the reveal.
  final bool isReady;

  bool get isMyTurn => active == viewer;

  int livesOf(CupSeat seat) => seat == CupSeat.host ? hostLives : guestLives;

  /// Whether the strongest hand was claimed, so it can only be called.
  bool get mustCall => claim == CupHand.all.last;

  /// Whether the claim held up. Null until the reveal.
  ///
  /// The dice may be better than the claim: it is a lie only if they are worse.
  bool? get claimWasTrue {
    final claim = this.claim;
    final dice = this.dice;
    if (phase != CupPhase.reveal || claim == null || dice == null) return null;
    final hand = CupHand.of(dice);
    return hand != null && hand.compareTo(claim) >= 0;
  }

  /// Who lost a life at the reveal: the caller if the claim was true.
  CupSeat? get roundLoser => switch (claimWasTrue) {
    null => null,
    true => active,
    false => active.other,
  };

  /// The winner, once someone has no lives left.
  CupSeat? get winner => hostLives == 0
      ? CupSeat.guest
      : guestLives == 0
      ? CupSeat.host
      : null;
}
