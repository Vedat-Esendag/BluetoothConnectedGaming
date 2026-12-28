import 'dart:math';

import 'package:bluetooth_connected_gaming/games/land_grab/land_action.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_loop.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_map.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_result.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_seat.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_view.dart';

/// The authoritative match, which exists only on the host (ADR-0003).
///
/// It is given no drawing until both are locked in, and [viewFor] gives none
/// out before the reveal. The same random source and actions always give the
/// same match.
class LandMatch {
  LandMatch({Random? random}) : _random = random ?? Random.secure();

  final Random _random;
  final Map<LandSeat, int> _coins = <LandSeat, int>{
    for (final seat in LandSeat.values) seat: 0,
  };
  final Map<LandSeat, LandLoop?> _loops = <LandSeat, LandLoop?>{};
  final Set<LandSeat> _done = <LandSeat>{};

  LandPhase _phase = LandPhase.lobby;
  LandMap? _map;
  int _round = 0;
  int _step = 0;

  /// What [seat] may know right now.
  LandView viewFor(LandSeat seat) {
    final isReveal = _phase == LandPhase.reveal;
    return LandView(
      viewer: seat,
      step: _step,
      phase: _phase,
      round: _round,
      hostCoins: _coins[LandSeat.host]!,
      guestCoins: _coins[LandSeat.guest]!,
      map: _map,
      hostLoop: isReveal ? _loops[LandSeat.host] : null,
      guestLoop: isReveal ? _loops[LandSeat.guest] : null,
      isDone: _done.contains(seat),
      friendIsDone: _done.contains(seat.other),
    );
  }

  /// Do [action] for [seat], who was looking at [step]. Returns false, changing
  /// nothing, if the rules do not allow it.
  bool apply(LandSeat seat, LandAction action, {required int step}) {
    if (step != _step || !_fits(action) || !_done.add(seat)) return false;
    if (action is ShowLoop) _loops[seat] = action.loop;
    // The first to finish leaves the step alone, or the other player's action
    // would be out of date.
    if (_done.length == LandSeat.values.length) _goOn();
    return true;
  }

  bool _fits(LandAction action) => switch (action) {
    Ready() => _phase == LandPhase.lobby || _phase == LandPhase.reveal,
    LockIn() => _phase == LandPhase.drawing,
    ShowLoop() => _phase == LandPhase.opening,
  };

  void _goOn() {
    switch (_phase) {
      case LandPhase.lobby:
        _startRound(0);
      case LandPhase.drawing:
        _phase = LandPhase.opening;
      case LandPhase.opening:
        _reveal();
      case LandPhase.reveal when _round == LandView.rounds - 1:
        _coins.updateAll((_, _) => 0);
        _startRound(0);
      case LandPhase.reveal:
        _startRound(_round + 1);
    }
    _done.clear();
    _step++;
  }

  void _startRound(int round) {
    _round = round;
    _map = LandMap.scatter(_random);
    _loops.clear();
    _phase = LandPhase.drawing;
  }

  void _reveal() {
    _phase = LandPhase.reveal;
    final result = LandResult(
      _map!,
      hostLoop: _loops[LandSeat.host],
      guestLoop: _loops[LandSeat.guest],
    );
    _coins.updateAll((seat, coins) => coins + result.coinsOf(seat));
  }
}
