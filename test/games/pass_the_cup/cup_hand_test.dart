import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_hand.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('finds the best hand in the dice', () {
    const hands = <(List<int>, CupHand?)>[
      (<int>[1, 2, 3, 4, 5], null),
      (<int>[2, 3, 4, 5, 6], null),
      (<int>[4, 1, 4, 2, 6], CupHand(CupRank.pair, 4)),
      (<int>[2, 5, 2, 5, 6], CupHand(CupRank.twoPairs, 5)),
      (<int>[3, 1, 3, 6, 3], CupHand(CupRank.three, 3)),
      (<int>[2, 6, 2, 6, 2], CupHand(CupRank.fullHouse, 2)),
      (<int>[1, 1, 6, 1, 1], CupHand(CupRank.four, 1)),
      (<int>[6, 6, 6, 6, 6], CupHand(CupRank.five, 6)),
    ];
    for (final (dice, hand) in hands) {
      expect(CupHand.of(dice), hand, reason: '$dice');
    }
  });

  test('ranks the kind first and the main number second', () {
    const pairOfSixes = CupHand(CupRank.pair, 6);
    expect(const CupHand(CupRank.three, 1).beats(pairOfSixes), isTrue);
    expect(const CupHand(CupRank.pair, 5).beats(pairOfSixes), isFalse);
    expect(pairOfSixes.beats(pairOfSixes), isFalse);
    expect(const CupHand(CupRank.pair, 1).beats(null), isTrue);
  });

  test('lists every claim once, weakest first', () {
    expect(CupHand.all, hasLength(35));
    for (var i = 1; i < CupHand.all.length; i++) {
      expect(CupHand.all[i].beats(CupHand.all[i - 1]), isTrue);
    }
    expect(CupHand.all, isNot(contains(const CupHand(CupRank.twoPairs, 1))));
    expect(CupHand.all.last, const CupHand(CupRank.five, 6));
  });

  test('reads the way a player would say it', () {
    expect(const CupHand(CupRank.pair, 6).label, 'pair of sixes');
    expect(const CupHand(CupRank.twoPairs, 5).label, 'two pairs, fives high');
    expect(const CupHand(CupRank.three, 5).label, 'three fives');
    expect(const CupHand(CupRank.fullHouse, 2).label, 'full house, twos');
  });
}
