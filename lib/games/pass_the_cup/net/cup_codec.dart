import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_action.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_hand.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_view.dart';

/// Payload keys, kept to a letter because every byte crosses a slow link.
abstract final class _Keys {
  static const String step = 's';
  static const String phase = 'p';
  static const String active = 'a';
  static const String hostLives = 'h';
  static const String guestLives = 'g';
  static const String claim = 'c';
  static const String rerolled = 'r';
  static const String dice = 'd';
  static const String ready = 'y';
  static const String kind = 'k';
}

abstract final class _Kinds {
  static const String sync = 'sync';
  static const String reroll = 'reroll';
  static const String claim = 'claim';
  static const String believe = 'believe';
  static const String call = 'call';
  static const String ready = 'ready';
}

/// What a guest sends the host.
sealed class CupRequest {
  const CupRequest();
}

/// "I am listening, tell me where we are."
class SyncRequest extends CupRequest {
  const SyncRequest();
}

/// Do [action], chosen while looking at [step].
class ActionRequest extends CupRequest {
  const ActionRequest(this.action, {required this.step});

  final CupAction action;
  final int step;
}

/// Encode a view for the player it belongs to.
Map<String, Object?> encodeCupView(CupView view) {
  final claim = view.claim;
  return <String, Object?>{
    _Keys.step: view.step,
    _Keys.phase: view.phase.index,
    _Keys.active: view.active.index,
    _Keys.hostLives: view.hostLives,
    _Keys.guestLives: view.guestLives,
    _Keys.rerolled: view.rerolled,
    if (claim != null) _Keys.claim: CupHand.all.indexOf(claim),
    if (view.dice != null) _Keys.dice: view.dice,
    if (view.isReady) _Keys.ready: true,
  };
}

/// Decode the guest's view, or null if it is malformed or describes a match
/// that cannot exist. A bad view is dropped, never repaired.
CupView? decodeCupView(Map<String, Object?> payload) {
  const viewer = CupSeat.guest;
  final step = _step(payload);
  final phase = _pick(CupPhase.values, payload[_Keys.phase]);
  final active = _pick(CupSeat.values, payload[_Keys.active]);
  final hostLives = _int(payload[_Keys.hostLives], CupView.startingLives);
  final guestLives = _int(payload[_Keys.guestLives], CupView.startingLives);
  final rerolled = _int(payload[_Keys.rerolled], cupDiceCount);
  if (step == null ||
      phase == null ||
      active == null ||
      hostLives == null ||
      guestLives == null ||
      rerolled == null) {
    return null;
  }

  final claim = _pick(CupHand.all, payload[_Keys.claim]);
  if (claim == null && payload[_Keys.claim] != null) return null;
  final dice = _dice(payload[_Keys.dice]);
  if (dice == null && payload[_Keys.dice] != null) return null;

  final ready = payload[_Keys.ready] ?? false;
  if (ready is! bool || (ready && phase != CupPhase.reveal)) return null;

  final seesDice = CupView.showsDice(
    viewer: viewer,
    phase: phase,
    active: active,
  );
  if (seesDice != (dice != null)) return null;
  // Only an opening turn has no claim, and nothing can beat the top one.
  if (phase != CupPhase.holding && claim == null) return null;
  if (phase == CupPhase.holding && claim == CupHand.all.last) return null;
  // Lives run out at a reveal, for one player at a time.
  final someoneIsOut = hostLives == 0 || guestLives == 0;
  if (someoneIsOut && phase != CupPhase.reveal) return null;
  if (hostLives == 0 && guestLives == 0) return null;

  return CupView(
    viewer: viewer,
    step: step,
    phase: phase,
    active: active,
    hostLives: hostLives,
    guestLives: guestLives,
    claim: claim,
    rerolled: rerolled,
    dice: dice,
    isReady: ready,
  );
}

/// Encode a request from the guest.
Map<String, Object?> encodeCupRequest(CupRequest request) => switch (request) {
  SyncRequest() => const <String, Object?>{_Keys.kind: _Kinds.sync},
  ActionRequest(:final action, :final step) => <String, Object?>{
    _Keys.step: step,
    ...switch (action) {
      Reroll(:final dice) => <String, Object?>{
        _Keys.kind: _Kinds.reroll,
        _Keys.dice: dice.toList(),
      },
      Claim(:final hand) => <String, Object?>{
        _Keys.kind: _Kinds.claim,
        _Keys.claim: CupHand.all.indexOf(hand),
      },
      Believe() => const <String, Object?>{_Keys.kind: _Kinds.believe},
      CallLiar() => const <String, Object?>{_Keys.kind: _Kinds.call},
      Ready() => const <String, Object?>{_Keys.kind: _Kinds.ready},
    },
  },
};

/// Decode a guest's request, or null if it is malformed. Whether it is allowed
/// is for the match to decide.
CupRequest? decodeCupRequest(Map<String, Object?> payload) {
  final kind = payload[_Keys.kind];
  if (kind == _Kinds.sync) return const SyncRequest();
  final step = _step(payload);
  final action = switch (kind) {
    _Kinds.reroll => _reroll(payload[_Keys.dice]),
    _Kinds.claim => _claim(payload[_Keys.claim]),
    _Kinds.believe => const Believe(),
    _Kinds.call => const CallLiar(),
    _Kinds.ready => const Ready(),
    _ => null,
  };
  if (step == null || action == null) return null;
  return ActionRequest(action, step: step);
}

int? _step(Map<String, Object?> payload) {
  final step = payload[_Keys.step];
  return step is int && step >= 0 ? step : null;
}

/// [value] if it is a whole number from 0 to [max].
int? _int(Object? value, int max) =>
    value is int && value >= 0 && value <= max ? value : null;

T? _pick<T>(List<T> values, Object? index) {
  final i = _int(index, values.length - 1);
  return i == null ? null : values[i];
}

List<int>? _dice(Object? value) {
  if (value is! List<Object?> || value.length != cupDiceCount) return null;
  final dice = value.whereType<int>().where((d) => d >= 1 && d <= 6).toList();
  return dice.length == cupDiceCount ? List<int>.unmodifiable(dice) : null;
}

Reroll? _reroll(Object? value) {
  if (value is! List<Object?> || value.length > cupDiceCount) return null;
  final positions = <int>{};
  for (final item in value) {
    final position = _int(item, cupDiceCount - 1);
    if (position == null || !positions.add(position)) return null;
  }
  return positions.isEmpty ? null : Reroll(positions);
}

Claim? _claim(Object? value) {
  final hand = _pick(CupHand.all, value);
  return hand == null ? null : Claim(hand);
}
