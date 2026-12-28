import 'dart:convert';
import 'dart:math';

import 'package:bluetooth_connected_gaming/games/land_grab/land_action.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_loop.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_match.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_seat.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_view.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/net/land_codec.dart';
import 'package:flutter_test/flutter_test.dart';

import 'loops.dart';

typedef _Payload = Map<String, Object?>;

/// As it looks after crossing the link.
_Payload _overTheWire(_Payload payload) =>
    jsonDecode(jsonEncode(payload)) as _Payload;

/// The guest's payload at each phase of a first round.
Map<LandPhase, _Payload> _payloads() {
  final match = LandMatch(random: Random(1));
  final payloads = <LandPhase, _Payload>{};
  for (final action in <LandAction>[
    const Ready(),
    const LockIn(),
    ShowLoop(everything),
    const Ready(),
  ]) {
    final view = match.viewFor(LandSeat.guest);
    payloads[view.phase] = _overTheWire(encodeLandView(view));
    for (final seat in LandSeat.values) {
      match.apply(seat, action, step: view.step);
    }
  }
  return payloads;
}

void main() {
  final payloads = _payloads();

  group('views', () {
    test('survive the trip in every phase', () {
      expect(payloads.keys, LandPhase.values);
      for (final MapEntry(key: phase, value: payload) in payloads.entries) {
        final view = decodeLandView(payload)!;
        expect(view.phase, phase);
        expect(view.viewer, LandSeat.guest);
        expect(_overTheWire(encodeLandView(view)), payload);
      }
    });

    void rejects(String what, LandPhase phase, _Payload changes) {
      test('with $what are dropped', () {
        final payload = <String, Object?>{...payloads[phase]!, ...changes};
        expect(decodeLandView(payload), isNull);
      });
    }

    const drawing = LandPhase.drawing;
    const reveal = LandPhase.reveal;
    rejects('a negative step', drawing, <String, Object?>{'s': -1});
    rejects('a fractional step', drawing, <String, Object?>{'s': 1.5});
    rejects('an unknown phase', drawing, <String, Object?>{'p': 4});
    rejects('a sixth round', drawing, <String, Object?>{'r': 5});
    rejects('flags that are not flags', drawing, <String, Object?>{'d': 1});
    rejects('a wrong friend flag', drawing, <String, Object?>{'f': 'yes'});
    rejects('coins before any reveal', drawing, <String, Object?>{'h': 1});
    rejects('negative coins', reveal, <String, Object?>{'g': -1});
    rejects(
      'more coins than the map holds',
      reveal,
      <String, Object?>{'h': 7, 'g': 7},
    );
    rejects('no map', drawing, <String, Object?>{'m': null});
    rejects('a short map', drawing, <String, Object?>{
      'm': <int>[1, 2, 1],
    });
    rejects('treasure off the map', drawing, <String, Object?>{
      'm': <Object?>[301, ...(payloads[drawing]!['m']! as List).skip(1)],
    });
    rejects('treasure of a wrong value', drawing, <String, Object?>{
      'm': <Object?>[30, 30, 9, ...(payloads[drawing]!['m']! as List).skip(3)],
    });
    rejects('a map in the lobby', LandPhase.lobby, <String, Object?>{
      'm': payloads[drawing]!['m'],
    });
    rejects('a loop before the reveal', drawing, <String, Object?>{
      'a': payloads[reveal]!['a'],
    });
    rejects('a broken loop', reveal, <String, Object?>{
      'b': <int>[1, 2, 3],
    });
  });

  group('requests', () {
    ActionRequest trip(LandAction action) =>
        decodeLandRequest(
              _overTheWire(encodeLandRequest(ActionRequest(action, step: 3))),
            )!
            as ActionRequest;

    test('survive the trip', () {
      expect(
        decodeLandRequest(encodeLandRequest(const SyncRequest())),
        isA<SyncRequest>(),
      );
      expect(trip(const Ready()).action, isA<Ready>());
      expect(trip(const LockIn()).action, isA<LockIn>());
      expect(trip(const LockIn()).step, 3);
      final shown = trip(ShowLoop(everything)).action as ShowLoop;
      expect(shown.loop!.points, everything.points);
      expect((trip(const ShowLoop(null)).action as ShowLoop).loop, isNull);
    });

    test('that are malformed are dropped', () {
      final tooLong = List<int>.filled(2 * (LandLoop.maxPoints + 1), 5);
      for (final payload in <_Payload>[
        <String, Object?>{},
        <String, Object?>{'k': 'cheat', 's': 1},
        <String, Object?>{'k': 'lock'},
        <String, Object?>{'k': 'lock', 's': -1},
        for (final loop in <Object>[
          'loop',
          <int>[],
          <int>[1, 1, 2, 2],
          <int>[1, 1, 2, 2, 3, 3, 4],
          <int>[1, 1, 2, 2, 3, -1],
          <int>[1, 1, 2, 2, 301, 3],
          <Object>[1, 1, 2, 2, 3, 3.5],
          <Object?>[1, 1, 2, 2, 3, null],
          tooLong,
        ])
          <String, Object?>{'k': 'show', 's': 1, 'l': loop},
      ]) {
        expect(decodeLandRequest(payload), isNull, reason: '$payload');
      }
    });
  });
}
