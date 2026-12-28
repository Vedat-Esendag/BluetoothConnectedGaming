import 'dart:math';

import 'package:bluetooth_connected_gaming/games/land_grab/land_action.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_loop.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_map.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_match.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_result.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_seat.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_view.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/net/land_codec.dart';
import 'package:flutter_test/flutter_test.dart';

import 'loops.dart';

/// A match and the step its players are looking at.
class _Table {
  _Table([int seed = 1]) : match = LandMatch(random: Random(seed));

  final LandMatch match;

  LandView get host => match.viewFor(LandSeat.host);
  LandView get guest => match.viewFor(LandSeat.guest);

  bool act(LandSeat seat, LandAction action) =>
      match.apply(seat, action, step: host.step);

  void both(LandAction action) {
    for (final seat in LandSeat.values) {
      expect(act(seat, action), isTrue);
    }
  }

  void play(LandLoop? hostLoop, LandLoop? guestLoop) {
    both(const Ready());
    both(const LockIn());
    expect(act(LandSeat.host, ShowLoop(hostLoop)), isTrue);
    expect(act(LandSeat.guest, ShowLoop(guestLoop)), isTrue);
  }
}

void main() {
  test('maps are fair to draw on', () {
    for (var seed = 0; seed < 300; seed++) {
      final treasures = LandMap.scatter(Random(seed)).treasures;
      expect(treasures.map((t) => t.coins), LandMap.coinValues);
      for (final (i, a) in treasures.indexed) {
        expect(a.at.x, inInclusiveRange(30, 270));
        expect(a.at.y, inInclusiveRange(30, 370));
        for (final b in treasures.skip(i + 1)) {
          expect(a.at.distanceTo(b.at), greaterThanOrEqualTo(60));
        }
      }
    }
  });

  group('treasure', () {
    final map = LandMap.scatter(Random(1));
    final last = map.treasures.length - 1;
    final only = squareAround(map.treasures[last].at);

    test('inside one loop goes to whoever drew it', () {
      final other = squareAround(map.treasures[0].at);
      final result = LandResult(map, hostLoop: only, guestLoop: other);
      expect(result.owners[last], LandSeat.host);
      expect(result.owners[0], LandSeat.guest);
      expect(result.owners.whereType<LandSeat>(), hasLength(2));
      expect(result.coinsOf(LandSeat.host), 3);
      expect(result.coinsOf(LandSeat.guest), 1);
      expect(result.sharedCoins, 0);
    });

    test('inside both goes to the shorter loop', () {
      final result = LandResult(map, hostLoop: everything, guestLoop: only);
      expect(result.shorter, LandSeat.guest);
      expect(result.sharedCoins, 3);
      expect(result.coinsOf(LandSeat.guest), 3);
      expect(result.coinsOf(LandSeat.host), LandMap.totalCoins - 3);
    });

    test('grabbing everything loses to grabbing a little less', () {
      final result = LandResult(
        map,
        hostLoop: everything,
        guestLoop: almostEverything,
      );
      expect(result.coinsOf(LandSeat.host), 0);
      expect(result.coinsOf(LandSeat.guest), LandMap.totalCoins);
    });

    test('inside two equally long loops goes to nobody', () {
      final result = LandResult(map, hostLoop: only, guestLoop: only);
      expect(result.shorter, isNull);
      expect(result.sharedCoins, 3);
      expect(result.owners, everyElement(isNull));
    });

    test('stays put when nobody drew', () {
      final result = LandResult(map, hostLoop: null, guestLoop: null);
      expect(result.owners, everyElement(isNull));
    });
  });

  test('nothing about a drawing is known before the reveal', () {
    final table = _Table();
    expect(table.guest.map, isNull);
    table
      ..both(const Ready())
      ..act(LandSeat.host, const LockIn());
    expect(table.guest.friendIsDone, isTrue);
    expect(table.host.friendIsDone, isFalse);

    // A drawing sent too early is refused, not kept.
    expect(table.act(LandSeat.guest, ShowLoop(everything)), isFalse);
    table
      ..act(LandSeat.guest, const LockIn())
      ..act(LandSeat.host, ShowLoop(everything));
    expect(table.guest.phase, LandPhase.opening);
    expect(table.guest.hostLoop, isNull);
    expect(encodeLandView(table.guest).toString(), isNot(contains('300')));

    table.act(LandSeat.guest, ShowLoop(almostEverything));
    expect(table.guest.hostLoop, everything);
    expect(table.host.guestLoop, almostEverything);
  });

  test('actions that do not fit are refused', () {
    final table = _Table();
    expect(table.act(LandSeat.host, const LockIn()), isFalse);
    expect(table.act(LandSeat.host, const Ready()), isTrue);
    expect(table.act(LandSeat.host, const Ready()), isFalse);
    expect(table.act(LandSeat.guest, const Ready()), isTrue);
    expect(table.act(LandSeat.host, const Ready()), isFalse);
    expect(
      table.match.apply(LandSeat.guest, const LockIn(), step: 0),
      isFalse,
      reason: 'that step is over',
    );
  });

  test('five rounds add up to a winner, then a rematch starts afresh', () {
    final table = _Table();
    for (var round = 0; round < LandView.rounds; round++) {
      expect(table.host.isOver, isFalse);
      table.play(everything, almostEverything);
      expect(table.host.round, round);
      expect(table.guest.guestCoins, (round + 1) * LandMap.totalCoins);
    }
    expect(table.host.isOver, isTrue);
    expect(table.host.winner, LandSeat.guest);

    table.both(const Ready());
    expect(table.host.round, 0);
    expect(table.host.guestCoins, 0);
    expect(table.host.isOver, isFalse);
  });

  test('a match can end in a draw', () {
    final table = _Table();
    for (var round = 0; round < LandView.rounds; round++) {
      table.play(everything, everything);
    }
    expect(table.host.isOver, isTrue);
    expect(table.host.winner, isNull);
  });

  test('the same seed and actions give the same match', () {
    List<String> states() {
      final table = _Table(7);
      return <String>[
        for (var round = 0; round < 7; round++) ...<String>[
          () {
            table.play(
              round.isEven ? everything : null,
              squareAround(const Point<int>(150, 200), reach: 40 + 10 * round),
            );
            return encodeLandView(table.guest).toString();
          }(),
        ],
      ];
    }

    expect(states(), states());
  });
}
