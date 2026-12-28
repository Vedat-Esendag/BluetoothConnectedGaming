import 'dart:convert';

import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_action.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_hand.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_view.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/net/cup_codec.dart';
import 'package:flutter_test/flutter_test.dart';

/// Through real JSON, as over the link.
Map<String, Object?> _wire(Map<String, Object?> payload) =>
    jsonDecode(jsonEncode(payload)) as Map<String, Object?>;

/// The guest holds the cup, answering "pair of ones".
const Map<String, Object?> _holding = <String, Object?>{
  's': 4,
  'p': 0,
  'a': 1,
  'h': 3,
  'g': 2,
  'r': 0,
  'c': 0,
  'd': <int>[1, 2, 3, 4, 5],
};

Map<String, Object?> _with(
  Map<String, Object?> changes, {
  List<String> without = const <String>[],
}) =>
    <String, Object?>{..._holding, ...changes}
      ..removeWhere((key, _) => without.contains(key));

void main() {
  group('a view', () {
    test('survives the trip', () {
      const view = CupView(
        viewer: CupSeat.guest,
        step: 9,
        phase: CupPhase.reveal,
        active: CupSeat.host,
        hostLives: 0,
        guestLives: 1,
        claim: CupHand(CupRank.fullHouse, 4),
        rerolled: 3,
        dice: <int>[4, 4, 4, 2, 2],
        isReady: true,
      );
      final decoded = decodeCupView(_wire(encodeCupView(view)))!;

      expect(decoded.viewer, CupSeat.guest);
      expect(decoded.step, 9);
      expect(decoded.phase, CupPhase.reveal);
      expect(decoded.active, CupSeat.host);
      expect((decoded.hostLives, decoded.guestLives), (0, 1));
      expect(decoded.claim, view.claim);
      expect(decoded.rerolled, 3);
      expect(decoded.dice, view.dice);
      expect(decoded.isReady, isTrue);
    });

    test('that is hostile or impossible is dropped', () {
      expect(decodeCupView(_wire(_holding)), isNotNull);
      final bad = <String, Map<String, Object?>>{
        'empty': <String, Object?>{},
        'negative step': _with(<String, Object?>{'s': -1}),
        'step as text': _with(<String, Object?>{'s': '4'}),
        'unknown phase': _with(<String, Object?>{'p': 3}),
        'unknown seat': _with(<String, Object?>{'a': 2}),
        'too many lives': _with(<String, Object?>{'h': 4}),
        'fractional lives': _with(<String, Object?>{'g': 1.5}),
        'too many re-rolls': _with(<String, Object?>{'r': 6}),
        'unknown claim': _with(<String, Object?>{'c': 35}),
        'four dice': _with(<String, Object?>{
          'd': <int>[1, 2, 3, 4],
        }),
        'a seven': _with(<String, Object?>{
          'd': <int>[1, 2, 3, 4, 7],
        }),
        'dice of mixed types': _with(<String, Object?>{
          'd': <Object?>[1, 2, 3, 4, null],
        }),
        'holder without dice': _with(
          const <String, Object?>{},
          without: <String>['d'],
        ),
        'dice that should be hidden': _with(<String, Object?>{'a': 0}),
        'nothing to answer': _with(
          <String, Object?>{'p': 1, 'a': 0},
          without: <String>['c'],
        ),
        'a claim nothing beats': _with(<String, Object?>{'c': 34}),
        'playing on with no lives': _with(<String, Object?>{'g': 0}),
        'two losers': _with(<String, Object?>{'p': 2, 'h': 0, 'g': 0}),
        'ready before the reveal': _with(<String, Object?>{'y': true}),
        'ready as a number': _with(<String, Object?>{'p': 2, 'y': 1}),
      };
      for (final MapEntry(key: name, value: payload) in bad.entries) {
        expect(decodeCupView(_wire(payload)), isNull, reason: name);
      }
    });
  });

  group('a request', () {
    test('survives the trip', () {
      CupAction send(CupAction action) {
        final sent = ActionRequest(action, step: 12);
        final got = decodeCupRequest(_wire(encodeCupRequest(sent)));
        expect((got! as ActionRequest).step, 12);
        return (got as ActionRequest).action;
      }

      expect((send(const Reroll(<int>{0, 4})) as Reroll).dice, <int>{0, 4});
      const hand = CupHand(CupRank.four, 2);
      expect((send(const Claim(hand)) as Claim).hand, hand);
      expect(send(const Believe()), isA<Believe>());
      expect(send(const CallLiar()), isA<CallLiar>());
      expect(send(const Ready()), isA<Ready>());
      expect(
        decodeCupRequest(_wire(encodeCupRequest(const SyncRequest()))),
        isA<SyncRequest>(),
      );
    });

    test('that is malformed is dropped', () {
      const bad = <String, Map<String, Object?>>{
        'empty': <String, Object?>{},
        'unknown kind': <String, Object?>{'k': 'peek', 's': 1},
        'kind of the wrong type': <String, Object?>{'k': 1, 's': 1},
        'no step': <String, Object?>{'k': 'call'},
        'no dice': <String, Object?>{'k': 'reroll', 's': 1, 'd': <int>[]},
        'die out of range': <String, Object?>{
          'k': 'reroll',
          's': 1,
          'd': <int>[5],
        },
        'same die twice': <String, Object?>{
          'k': 'reroll',
          's': 1,
          'd': <int>[1, 1],
        },
        'too many dice': <String, Object?>{
          'k': 'reroll',
          's': 1,
          'd': <int>[0, 1, 2, 3, 4, 0],
        },
        'unknown claim': <String, Object?>{'k': 'claim', 's': 1, 'c': -1},
        'claim missing': <String, Object?>{'k': 'claim', 's': 1},
      };
      for (final MapEntry(key: name, value: payload) in bad.entries) {
        expect(decodeCupRequest(_wire(payload)), isNull, reason: name);
      }
    });
  });
}
