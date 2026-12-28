import 'dart:math';

import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_action.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_hand.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_view.dart';

/// The authoritative match, which exists only on the host (ADR-0003).
///
/// It owns the dice and the randomness. Nothing outside reads the dice
/// directly: [viewFor] hands each player only what that player may see. The
/// same random source and actions always give the same match.
class CupMatch {
  CupMatch({Random? random}) : _random = random ?? Random.secure() {
    _startRound(_random.nextBool() ? CupSeat.host : CupSeat.guest);
  }

  final Random _random;
  final Map<CupSeat, int> _lives = <CupSeat, int>{
    for (final seat in CupSeat.values) seat: CupView.startingLives,
  };

  List<int> _dice = const <int>[];
  CupPhase _phase = CupPhase.holding;
  late CupSeat _active;
  CupHand? _claim;
  int _rerolled = 0;
  int _step = 0;
  final Set<CupSeat> _ready = <CupSeat>{};

  /// What [seat] may know right now.
  CupView viewFor(CupSeat seat) => CupView(
    viewer: seat,
    step: _step,
    phase: _phase,
    active: _active,
    hostLives: _lives[CupSeat.host]!,
    guestLives: _lives[CupSeat.guest]!,
    claim: _claim,
    rerolled: _rerolled,
    dice: CupView.showsDice(viewer: seat, phase: _phase, active: _active)
        ? List<int>.unmodifiable(_dice)
        : null,
    isReady: _ready.contains(seat),
  );

  /// Do [action] for [seat], who was looking at [step]. Returns false, changing
  /// nothing, if the rules do not allow it.
  bool apply(CupSeat seat, CupAction action, {required int step}) {
    if (step != _step) return false;
    final isTheirTurn = seat == _active;
    switch (action) {
      case Reroll(:final dice)
          when isTheirTurn && _phase == CupPhase.holding && _canReroll(dice):
        _reroll(dice);
      case Claim(:final hand)
          when isTheirTurn && _phase == CupPhase.holding && hand.beats(_claim):
        _claim = hand;
        _phase = CupPhase.answering;
        _active = seat.other;
      case Believe()
          when isTheirTurn &&
              _phase == CupPhase.answering &&
              _claim != CupHand.all.last:
        _phase = CupPhase.holding;
        _rerolled = 0;
      case CallLiar() when isTheirTurn && _phase == CupPhase.answering:
        _reveal();
      case Ready() when _phase == CupPhase.reveal && _ready.add(seat):
        // The first to be ready leaves the step alone, or the other player's
        // tap would be out of date.
        if (_ready.length < CupSeat.values.length) return true;
        _goOn();
      default:
        return false;
    }
    _step++;
    return true;
  }

  bool _canReroll(Set<int> dice) =>
      _rerolled == 0 &&
      dice.isNotEmpty &&
      dice.every((i) => i >= 0 && i < cupDiceCount);

  void _reroll(Set<int> dice) {
    _dice = <int>[
      for (var i = 0; i < cupDiceCount; i++)
        if (dice.contains(i)) _rollDie() else _dice[i],
    ];
    _rerolled = dice.length;
  }

  void _reveal() {
    _phase = CupPhase.reveal;
    final loser = _roundLoser;
    _lives[loser] = _lives[loser]! - 1;
  }

  /// The loser opens the next round, and the rematch after a lost match.
  void _goOn() {
    final loser = _roundLoser;
    if (_lives[loser] == 0) {
      _lives.updateAll((_, _) => CupView.startingLives);
    }
    _startRound(loser);
  }

  CupSeat get _roundLoser => viewFor(CupSeat.host).roundLoser!;

  void _startRound(CupSeat opener) {
    _dice = <int>[for (var i = 0; i < cupDiceCount; i++) _rollDie()];
    _active = opener;
    _phase = CupPhase.holding;
    _claim = null;
    _rerolled = 0;
    _ready.clear();
  }

  int _rollDie() => _random.nextInt(6) + 1;
}
