import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_hand.dart';

/// Something a player asks to do. The match decides whether it is allowed.
sealed class CupAction {
  const CupAction();
}

/// Re-roll some of the dice, once a turn.
class Reroll extends CupAction {
  const Reroll(this.dice);

  /// Positions of the dice to roll again, 0 to 4.
  final Set<int> dice;
}

/// Claim a hand, true or not, and pass the cup.
class Claim extends CupAction {
  const Claim(this.hand);

  final CupHand hand;
}

/// Believe the claim and take the cup.
class Believe extends CupAction {
  const Believe();
}

/// Call the claim a lie and lift the cup.
class CallLiar extends CupAction {
  const CallLiar();
}

/// Ready to go on from a reveal, to the next round or to a rematch.
class Ready extends CupAction {
  const Ready();
}
