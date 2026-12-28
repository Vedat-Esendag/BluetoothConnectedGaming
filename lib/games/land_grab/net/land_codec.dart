import 'dart:math';

import 'package:bluetooth_connected_gaming/games/land_grab/land_action.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_loop.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_map.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_seat.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_view.dart';

/// Payload keys, kept to a letter because every byte crosses a slow link.
abstract final class _Keys {
  static const String step = 's';
  static const String phase = 'p';
  static const String round = 'r';
  static const String hostCoins = 'h';
  static const String guestCoins = 'g';
  static const String map = 'm';
  static const String hostLoop = 'a';
  static const String guestLoop = 'b';
  static const String done = 'd';
  static const String friendDone = 'f';
  static const String kind = 'k';
  static const String loop = 'l';
}

abstract final class _Kinds {
  static const String sync = 'sync';
  static const String ready = 'ready';
  static const String lock = 'lock';
  static const String show = 'show';
}

/// What a guest sends the host.
sealed class LandRequest {
  const LandRequest();
}

/// "I am listening, tell me where we are."
class SyncRequest extends LandRequest {
  const SyncRequest();
}

/// Do [action], chosen while looking at [step].
class ActionRequest extends LandRequest {
  const ActionRequest(this.action, {required this.step});

  final LandAction action;
  final int step;
}

/// Encode a view for the player it belongs to.
Map<String, Object?> encodeLandView(LandView view) {
  final map = view.map;
  final hostLoop = view.hostLoop;
  final guestLoop = view.guestLoop;
  return <String, Object?>{
    _Keys.step: view.step,
    _Keys.phase: view.phase.index,
    _Keys.round: view.round,
    _Keys.hostCoins: view.hostCoins,
    _Keys.guestCoins: view.guestCoins,
    if (map != null)
      _Keys.map: <int>[
        for (final treasure in map.treasures) ...<int>[
          treasure.at.x,
          treasure.at.y,
          treasure.coins,
        ],
      ],
    if (hostLoop != null) _Keys.hostLoop: _encodeLoop(hostLoop),
    if (guestLoop != null) _Keys.guestLoop: _encodeLoop(guestLoop),
    if (view.isDone) _Keys.done: true,
    if (view.friendIsDone) _Keys.friendDone: true,
  };
}

/// Decode the guest's view, or null if it is malformed or describes a match
/// that cannot exist. A bad view is dropped, never repaired.
LandView? decodeLandView(Map<String, Object?> payload) {
  final step = _step(payload);
  final phaseIndex = _int(
    payload[_Keys.phase],
    max: LandPhase.values.length - 1,
  );
  final round = _int(payload[_Keys.round], max: LandView.rounds - 1);
  final done = payload[_Keys.done] ?? false;
  final friendDone = payload[_Keys.friendDone] ?? false;
  if (step == null ||
      phaseIndex == null ||
      round == null ||
      done is! bool ||
      friendDone is! bool) {
    return null;
  }

  final phase = LandPhase.values[phaseIndex];
  final isReveal = phase == LandPhase.reveal;
  final maxCoins = (isReveal ? round + 1 : round) * LandMap.totalCoins;
  final hostCoins = _int(payload[_Keys.hostCoins], max: maxCoins);
  final guestCoins = _int(payload[_Keys.guestCoins], max: maxCoins);
  if (hostCoins == null || guestCoins == null) return null;
  if (hostCoins + guestCoins > maxCoins) return null;

  final map = _map(payload[_Keys.map]);
  if (map == null && payload[_Keys.map] != null) return null;
  // Every phase but the lobby has a map.
  if ((map == null) != (phase == LandPhase.lobby)) return null;

  final hostLoop = _loop(payload[_Keys.hostLoop]);
  final guestLoop = _loop(payload[_Keys.guestLoop]);
  if (hostLoop == null && payload[_Keys.hostLoop] != null) return null;
  if (guestLoop == null && payload[_Keys.guestLoop] != null) return null;
  if (!isReveal && (hostLoop != null || guestLoop != null)) return null;

  return LandView(
    viewer: LandSeat.guest,
    step: step,
    phase: phase,
    round: round,
    hostCoins: hostCoins,
    guestCoins: guestCoins,
    map: map,
    hostLoop: hostLoop,
    guestLoop: guestLoop,
    isDone: done,
    friendIsDone: friendDone,
  );
}

/// Encode a request from the guest.
Map<String, Object?> encodeLandRequest(LandRequest request) =>
    switch (request) {
      SyncRequest() => const <String, Object?>{_Keys.kind: _Kinds.sync},
      ActionRequest(:final action, :final step) => <String, Object?>{
        _Keys.step: step,
        ...switch (action) {
          Ready() => const <String, Object?>{_Keys.kind: _Kinds.ready},
          LockIn() => const <String, Object?>{_Keys.kind: _Kinds.lock},
          ShowLoop(:final loop) => <String, Object?>{
            _Keys.kind: _Kinds.show,
            if (loop != null) _Keys.loop: _encodeLoop(loop),
          },
        },
      },
    };

/// Decode a guest's request, or null if it is malformed. Whether it is allowed
/// is for the match to decide.
LandRequest? decodeLandRequest(Map<String, Object?> payload) {
  final kind = payload[_Keys.kind];
  if (kind == _Kinds.sync) return const SyncRequest();
  final step = _step(payload);
  final action = switch (kind) {
    _Kinds.ready => const Ready(),
    _Kinds.lock => const LockIn(),
    _Kinds.show => _show(payload[_Keys.loop]),
    _ => null,
  };
  if (step == null || action == null) return null;
  return ActionRequest(action, step: step);
}

int? _step(Map<String, Object?> payload) {
  final step = payload[_Keys.step];
  return step is int && step >= 0 ? step : null;
}

/// [value] if it is a whole number from [min] to [max].
int? _int(Object? value, {required int max, int min = 0}) =>
    value is int && value >= min && value <= max ? value : null;

List<int> _encodeLoop(LandLoop loop) => <int>[
  for (final point in loop.points) ...<int>[point.x, point.y],
];

/// A point on the map, or null if either number is not.
Point<int>? _point(Object? x, Object? y) {
  if (x is! int || y is! int) return null;
  final point = Point<int>(x, y);
  return LandMap.holds(point) ? point : null;
}

LandLoop? _loop(Object? value) {
  if (value is! List<Object?> ||
      value.length.isOdd ||
      value.length < 2 * LandLoop.minPoints ||
      value.length > 2 * LandLoop.maxPoints) {
    return null;
  }
  final points = <Point<int>>[];
  for (var i = 0; i < value.length; i += 2) {
    final point = _point(value[i], value[i + 1]);
    if (point == null) return null;
    points.add(point);
  }
  return LandLoop(points);
}

ShowLoop? _show(Object? value) {
  final loop = _loop(value);
  return loop == null && value != null ? null : ShowLoop(loop);
}

LandMap? _map(Object? value) {
  const values = LandMap.coinValues;
  if (value is! List<Object?> || value.length != 3 * values.length) return null;
  final treasures = <Treasure>[];
  for (var i = 0; i < values.length; i++) {
    final at = _point(value[3 * i], value[3 * i + 1]);
    if (at == null || value[3 * i + 2] != values[i]) return null;
    treasures.add(Treasure(at, values[i]));
  }
  return LandMap(treasures);
}
