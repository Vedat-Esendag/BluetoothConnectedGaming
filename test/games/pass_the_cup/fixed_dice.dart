import 'dart:math';

import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_match.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_view.dart';

/// A [Random] that rolls the listed dice in order. Running out is a test bug
/// and throws.
class FixedDice implements Random {
  FixedDice(this._rolls, {this.hostOpens = true});

  final bool hostOpens;
  final List<int> _rolls;
  int _next = 0;

  @override
  bool nextBool() => hostOpens;

  @override
  int nextInt(int max) => _rolls[_next++] - 1;

  @override
  double nextDouble() => throw UnsupportedError('dice only');
}

/// A match with known dice, opened by the host unless told otherwise.
CupMatch matchWith(List<int> rolls, {CupSeat opener = CupSeat.host}) =>
    CupMatch(random: FixedDice(rolls, hostOpens: opener == CupSeat.host));
