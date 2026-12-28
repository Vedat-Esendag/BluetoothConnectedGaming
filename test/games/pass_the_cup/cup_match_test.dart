import 'dart:math';

import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_action.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_hand.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_match.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_view.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixed_dice.dart';

const CupSeat _host = CupSeat.host;
const CupSeat _guest = CupSeat.guest;
const List<int> _threeFives = <int>[5, 5, 5, 1, 2];
const Claim _claimThreeFives = Claim(CupHand(CupRank.three, 5));

/// Plays [action] from the current step.
bool _play(CupMatch match, CupSeat seat, CupAction action) =>
    match.apply(seat, action, step: match.viewFor(seat).step);

void _readyBoth(CupMatch match) {
  expect(_play(match, _host, const Ready()), isTrue);
  expect(_play(match, _guest, const Ready()), isTrue);
}

void main() {
  group('a turn', () {
    test('re-rolls only the chosen dice, once', () {
      final match = matchWith(<int>[..._threeFives, 6, 4]);

      expect(_play(match, _host, const Reroll(<int>{3, 4})), isTrue);
      expect(match.viewFor(_host).dice, <int>[5, 5, 5, 6, 4]);
      expect(match.viewFor(_host).rerolled, 2);
      expect(_play(match, _host, const Reroll(<int>{0})), isFalse);
    });

    test('refuses a re-roll of nothing or of dice that do not exist', () {
      final match = matchWith(_threeFives);
      expect(_play(match, _host, const Reroll(<int>{})), isFalse);
      expect(_play(match, _host, const Reroll(<int>{5})), isFalse);
      expect(_play(match, _host, const Reroll(<int>{-1})), isFalse);
      expect(match.viewFor(_host).dice, _threeFives);
    });

    test('believing hands over the cup, to be claimed higher', () {
      final match = matchWith(<int>[..._threeFives, 5]);
      _play(match, _host, _claimThreeFives);
      expect(_play(match, _guest, const Believe()), isTrue);

      final view = match.viewFor(_guest);
      expect(view.phase, CupPhase.holding);
      expect(view.dice, _threeFives, reason: 'the same dice, not a new roll');
      expect(_play(match, _guest, _claimThreeFives), isFalse);
      expect(
        _play(match, _guest, const Reroll(<int>{3})),
        isTrue,
        reason: 'each turn has its own re-roll',
      );
      expect(
        _play(match, _guest, const Claim(CupHand(CupRank.four, 5))),
        isTrue,
      );
      expect(match.viewFor(_host).isMyTurn, isTrue);
    });

    test('the top claim cannot be believed, only called', () {
      final match = matchWith(_threeFives);
      _play(match, _host, Claim(CupHand.all.last));

      expect(match.viewFor(_guest).mustCall, isTrue);
      expect(_play(match, _guest, const Believe()), isFalse);
      expect(_play(match, _guest, const CallLiar()), isTrue);
    });

    test('belongs to one player', () {
      final match = matchWith(_threeFives);
      for (final action in const <CupAction>[
        Reroll(<int>{0}),
        _claimThreeFives,
        Believe(),
        CallLiar(),
        Ready(),
      ]) {
        expect(_play(match, _guest, action), isFalse, reason: '$action');
      }
      _play(match, _host, _claimThreeFives);
      expect(_play(match, _host, const CallLiar()), isFalse);
      expect(_play(match, _host, const Believe()), isFalse);
    });

    test('an action for an earlier step is refused', () {
      final match = matchWith(<int>[..._threeFives, 1]);
      final step = match.viewFor(_host).step;
      _play(match, _host, const Reroll(<int>{4}));
      expect(match.apply(_host, _claimThreeFives, step: step), isFalse);
    });
  });

  group('a call', () {
    CupView callOn(List<int> dice, CupHand claim) {
      final match = matchWith(dice);
      _play(match, _host, Claim(claim));
      _play(match, _guest, const CallLiar());
      return match.viewFor(_guest);
    }

    test('costs the caller a life when the claim was true', () {
      final view = callOn(_threeFives, const CupHand(CupRank.three, 5));
      expect(view.claimWasTrue, isTrue);
      expect((view.hostLives, view.guestLives), (3, 2));
    });

    test('costs the liar a life', () {
      final view = callOn(_threeFives, const CupHand(CupRank.three, 6));
      expect(view.claimWasTrue, isFalse);
      expect((view.hostLives, view.guestLives), (2, 3));
    });

    test('dice better than the claim are not a lie', () {
      final view = callOn(
        const <int>[2, 2, 2, 2, 1],
        const CupHand(CupRank.three, 5),
      );
      expect(view.roundLoser, _guest);
    });

    test('any claim on five different dice is a lie', () {
      final view = callOn(
        const <int>[1, 2, 3, 4, 6],
        const CupHand(CupRank.pair, 1),
      );
      expect(view.roundLoser, _host);
    });
  });

  group('after a reveal', () {
    test('play goes on when both are ready, and the loser opens', () {
      final match = matchWith(<int>[..._threeFives, 1, 2, 3, 4, 5]);
      _play(match, _host, _claimThreeFives);
      _play(match, _guest, const CallLiar());

      final step = match.viewFor(_host).step;
      expect(match.apply(_host, const Ready(), step: step), isTrue);
      expect(match.viewFor(_host).isReady, isTrue);
      expect(match.viewFor(_guest).isReady, isFalse);
      expect(match.viewFor(_guest).phase, CupPhase.reveal);
      expect(match.apply(_host, const Ready(), step: step), isFalse);
      expect(match.apply(_guest, const Ready(), step: step), isTrue);

      final view = match.viewFor(_guest);
      expect(view.phase, CupPhase.holding);
      expect(view.isMyTurn, isTrue);
      expect(view.claim, isNull);
      expect(view.isReady, isFalse);
      expect(view.dice, <int>[1, 2, 3, 4, 5]);
    });

    test('three lost lives end the match, and a rematch resets them', () {
      final match = matchWith(<int>[
        for (var round = 0; round < 4; round++) ..._threeFives,
      ]);
      const lie = Claim(CupHand(CupRank.five, 1));
      for (var lives = 2; lives >= 0; lives--) {
        _play(match, _host, lie);
        _play(match, _guest, const CallLiar());
        expect(match.viewFor(_host).hostLives, lives);
        expect(match.viewFor(_host).winner, lives == 0 ? _guest : isNull);
        _readyBoth(match);
      }
      final view = match.viewFor(_host);
      expect((view.hostLives, view.guestLives), (3, 3));
      expect(view.winner, isNull);
      expect(view.isMyTurn, isTrue);
    });
  });

  test('each player is shown the dice only when allowed', () {
    final match = matchWith(<int>[..._threeFives, ..._threeFives]);
    bool sees(CupSeat seat) => match.viewFor(seat).dice != null;

    expect((sees(_host), sees(_guest)), (true, false));
    _play(match, _host, _claimThreeFives);
    expect((sees(_host), sees(_guest)), (true, false));
    _play(match, _guest, const Believe());
    expect((sees(_host), sees(_guest)), (false, true));
    _play(match, _guest, const Claim(CupHand(CupRank.four, 5)));
    expect((sees(_host), sees(_guest)), (false, true));
    _play(match, _host, const CallLiar());
    expect((sees(_host), sees(_guest)), (true, true));
  });

  test('the same seed and actions give the same match', () {
    List<Object?> playOut() {
      final match = CupMatch(random: Random(7));
      final trace = <Object?>[];
      for (var i = 0; i < 60; i++) {
        final seat = match.viewFor(_host).active;
        final view = match.viewFor(seat);
        switch (view.phase) {
          case CupPhase.holding when view.rerolled == 0:
            _play(match, seat, const Reroll(<int>{0, 2}));
          case CupPhase.holding:
            final next = CupHand.all.firstWhere((h) => h.beats(view.claim));
            _play(match, seat, Claim(next));
          case CupPhase.answering:
            _play(match, seat, i % 3 == 0 ? const CallLiar() : const Believe());
          case CupPhase.reveal:
            _readyBoth(match);
        }
        final after = match.viewFor(seat);
        trace.addAll(<Object?>[
          after.step,
          after.phase,
          after.active,
          after.hostLives,
          after.guestLives,
          after.claim,
          ...?after.dice,
        ]);
      }
      return trace;
    }

    expect(playOut(), playOut());
  });
}
