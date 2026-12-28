import 'package:flutter/foundation.dart' show immutable;

/// How many dice are under the cup.
const int cupDiceCount = 5;

/// The kinds of hand, weakest first.
enum CupRank {
  pair('Pair'),
  twoPairs('Two pairs'),
  three('Three'),
  fullHouse('Full house'),
  four('Four'),
  five('Five');

  const CupRank(this.label);

  /// Name on the claim buttons.
  final String label;
}

const List<String> _faceNames = <String>[
  'one',
  'two',
  'three',
  'four',
  'five',
  'six',
];

/// The name of a die face, for example "six".
String cupFaceName(int face) => _faceNames[face - 1];

String _plural(int face) => face == 6 ? 'sixes' : '${cupFaceName(face)}s';

/// A hand as players say it: a [rank] and its main number, such as "three
/// fives". The other dice are never part of a claim.
///
/// The main number is the higher pair of two pairs, and the three of a full
/// house. Five dice that all differ make no hand, so that player has to bluff.
@immutable
class CupHand implements Comparable<CupHand> {
  const CupHand(this.rank, this.face) : assert(face >= 1 && face <= 6, 'face');

  /// The best hand in [dice], or null if no two match.
  static CupHand? of(List<int> dice) {
    final counts = List<int>.filled(7, 0);
    for (final die in dice) {
      counts[die]++;
    }
    // Most of a kind first, then the higher face.
    final faces = <int>[for (var f = 6; f >= 1; f--) f]
      ..sort((a, b) {
        final byCount = counts[b].compareTo(counts[a]);
        return byCount != 0 ? byCount : b.compareTo(a);
      });
    final hasSecondPair = counts[faces[1]] >= 2;
    final rank = switch (counts[faces.first]) {
      5 => CupRank.five,
      4 => CupRank.four,
      3 => hasSecondPair ? CupRank.fullHouse : CupRank.three,
      2 => hasSecondPair ? CupRank.twoPairs : CupRank.pair,
      _ => null,
    };
    return rank == null ? null : CupHand(rank, faces.first);
  }

  /// Every hand that can be claimed, weakest first. "Two pairs, ones" is
  /// missing because the higher pair cannot be ones.
  static final List<CupHand> all = List<CupHand>.unmodifiable(<CupHand>[
    for (final rank in CupRank.values)
      for (var face = rank == CupRank.twoPairs ? 2 : 1; face <= 6; face++)
        CupHand(rank, face),
  ]);

  final CupRank rank;

  /// The main number, 1 to 6.
  final int face;

  /// Whether this may be claimed over [standing], the claim on the table.
  bool beats(CupHand? standing) => standing == null || compareTo(standing) > 0;

  /// The hand in words, for example "full house, fives".
  String get label => switch (rank) {
    CupRank.pair => 'pair of ${_plural(face)}',
    CupRank.twoPairs => 'two pairs, ${_plural(face)} high',
    CupRank.three => 'three ${_plural(face)}',
    CupRank.fullHouse => 'full house, ${_plural(face)}',
    CupRank.four => 'four ${_plural(face)}',
    CupRank.five => 'five ${_plural(face)}',
  };

  @override
  int compareTo(CupHand other) {
    final byRank = rank.index.compareTo(other.rank.index);
    return byRank != 0 ? byRank : face.compareTo(other.face);
  }

  @override
  bool operator ==(Object other) =>
      other is CupHand && other.rank == rank && other.face == face;

  @override
  int get hashCode => Object.hash(rank, face);

  @override
  String toString() => 'CupHand($label)';
}
