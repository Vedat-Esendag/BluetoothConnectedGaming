import 'package:flutter/foundation.dart' show immutable, mapEquals, setEquals;

/// The two players.
enum PoolPlayer {
  one,
  two;

  PoolPlayer get other => this == one ? two : one;
}

/// A player's assigned group of object balls.
enum BallGroup {
  /// Balls 1–7.
  solids,

  /// Balls 9–15.
  stripes;

  /// The ids belonging to this group.
  Set<int> get ids => this == solids
      ? const <int>{1, 2, 3, 4, 5, 6, 7}
      : const <int>{9, 10, 11, 12, 13, 14, 15};

  /// The other group.
  BallGroup get other => this == solids ? stripes : solids;
}

/// Why a shot was a foul, or null if it was legal.
enum PoolFoul {
  /// The cue ball was pocketed.
  scratch,

  /// The cue ball touched nothing.
  noContact,

  /// The cue ball struck a ball the shooter was not entitled to hit first.
  wrongBallFirst,

  /// Nothing was pocketed and no ball reached a cushion.
  noRail,
}

/// An immutable snapshot of the rules/turn state.
@immutable
class PoolGameState {
  const PoolGameState({
    required this.currentPlayer,
    this.winner,
    this.groups = const <PoolPlayer, BallGroup>{},
    this.lastFoul,
    this.ballInHand = false,
    this.pocketed = const <int>{},
    this.isBreak = false,
    this.gamesWon = const <PoolPlayer, int>{},
  });

  /// Whose turn it is to shoot.
  final PoolPlayer currentPlayer;

  /// The winner, or null while the game is ongoing.
  final PoolPlayer? winner;

  /// Each player's group, once the table is no longer open.
  final Map<PoolPlayer, BallGroup> groups;

  /// Why the previous shot was a foul, or null if it was legal.
  final PoolFoul? lastFoul;

  /// Whether the incoming player may place the cue ball (after a foul).
  final bool ballInHand;

  /// Every object ball that is down.
  final Set<int> pocketed;

  /// Whether the next shot is the break. The breaker may place the cue ball
  /// behind the head string first.
  final bool isBreak;

  /// How many games each player has won since they sat down, this one included.
  final Map<PoolPlayer, int> gamesWon;

  /// How many games [player] has won.
  int gamesWonBy(PoolPlayer player) => gamesWon[player] ?? 0;

  /// Whether the player to shoot may move the cue ball first.
  bool get mayPlaceCue => !isGameOver && (ballInHand || isBreak);

  /// The balls [player] still has to pot, lowest first: their group, then the
  /// 8-ball once the group is cleared. Null while the table is open.
  List<int>? remainingFor(PoolPlayer player) {
    final group = groups[player];
    if (group == null) return null;
    final left = group.ids.difference(pocketed).toList()..sort();
    return left.isEmpty ? const <int>[PoolRulesEngine.eightBall] : left;
  }

  /// Whether groups have been assigned yet.
  bool get isTableOpen => groups.isEmpty;

  /// The group [player] is shooting, or null while the table is open.
  BallGroup? groupFor(PoolPlayer player) => groups[player];

  bool get isGameOver => winner != null;

  @override
  bool operator ==(Object other) =>
      other is PoolGameState &&
      other.currentPlayer == currentPlayer &&
      other.winner == winner &&
      other.lastFoul == lastFoul &&
      other.ballInHand == ballInHand &&
      other.isBreak == isBreak &&
      setEquals(other.pocketed, pocketed) &&
      PoolPlayer.values.every(
        (player) => other.gamesWonBy(player) == gamesWonBy(player),
      ) &&
      mapEquals(other.groups, groups);

  @override
  int get hashCode => Object.hash(
    currentPlayer,
    winner,
    lastFoul,
    ballInHand,
    isBreak,
    gamesWonBy(PoolPlayer.one),
    gamesWonBy(PoolPlayer.two),
    groups[PoolPlayer.one],
    groups[PoolPlayer.two],
    Object.hashAllUnordered(pocketed),
  );

  @override
  String toString() =>
      'PoolGameState(currentPlayer: $currentPlayer, winner: $winner, '
      'groups: $groups, lastFoul: $lastFoul, ballInHand: $ballInHand, '
      'pocketed: $pocketed, isBreak: $isBreak, gamesWon: $gamesWon)';
}

/// What happened during one completed shot, as observed by the simulation.
@immutable
class ShotOutcome {
  const ShotOutcome({
    this.pocketed = const <int>{},
    this.cuePocketed = false,
    this.firstBallStruck,
    this.railContacted = true,
  });

  /// Every ball id that dropped this shot.
  final Set<int> pocketed;

  /// Whether the cue ball scratched.
  final bool cuePocketed;

  /// The first ball the cue ball touched, or null if it touched none.
  final int? firstBallStruck;

  /// Whether any ball reached a cushion after the cue ball's first contact.
  final bool railContacted;
}

/// 8-ball rules: group assignment, fouls, turn order, and the win condition
/// (#22).
///
/// Pure Dart with no Flame or forge2d dependency, so every rule is unit-tested
/// without a physics world. It is told what happened ([ShotOutcome]) and decides
/// what it means; it never inspects the table itself.
///
/// These are friendly house rules rather than tournament ones (ADR-0013): no
/// shot is called, a weak break is not penalised, an 8-ball potted on the break
/// is spotted and play goes on, and every foul gives ball in hand anywhere.
class PoolRulesEngine {
  /// A new game, opened by [breaker], between players who have already won
  /// [gamesWon].
  PoolRulesEngine({
    PoolPlayer breaker = PoolPlayer.one,
    Map<PoolPlayer, int> gamesWon = const <PoolPlayer, int>{},
  }) : _currentPlayer = breaker,
       _gamesWon = Map<PoolPlayer, int>.of(gamesWon);

  /// The id of the 8-ball.
  static const int eightBall = 8;

  /// The id of the cue ball.
  static const int cueBall = 0;

  final Set<int> _pocketed = <int>{};
  final Map<PoolPlayer, BallGroup> _groups = <PoolPlayer, BallGroup>{};

  final Map<PoolPlayer, int> _gamesWon;

  PoolPlayer _currentPlayer;
  PoolPlayer? _winner;
  PoolFoul? _lastFoul;
  bool _ballInHand = false;
  bool _isBreak = true;

  /// The current rules state.
  PoolGameState get state => PoolGameState(
    currentPlayer: _currentPlayer,
    winner: _winner,
    groups: Map<PoolPlayer, BallGroup>.unmodifiable(_groups),
    lastFoul: _lastFoul,
    ballInHand: _ballInHand,
    pocketed: Set<int>.unmodifiable(_pocketed),
    isBreak: _isBreak,
    gamesWon: Map<PoolPlayer, int>.unmodifiable(_gamesWon),
  );

  /// Whether [player] has cleared their group and may shoot the 8-ball.
  bool isOnTheEightBall(PoolPlayer player) {
    final group = _groups[player];
    if (group == null) return false;
    return group.ids.every(_pocketed.contains);
  }

  /// Apply the outcome of one completed shot.
  void applyShot(ShotOutcome outcome) {
    if (_winner != null) return;

    // Everything is judged against the table as it was *before* this shot.
    // Scoring the balls first would mean the shot that pots the last ball of
    // your group is judged as if you were already on the 8-ball — so a
    // perfectly legal clearance would read as hitting the wrong ball first.
    final wasOnEightBall = isOnTheEightBall(_currentPlayer);

    final foul = _foulFor(outcome, onEightBall: wasOnEightBall);
    final wasBreak = _isBreak;
    if (outcome.firstBallStruck != null) _isBreak = false;

    // After the break, the 8-ball ends the game either way — a win only if the
    // shooter had already cleared their group and the shot was clean. Potting
    // the last group ball and the 8-ball in one shot is a loss: the group was
    // not clear when the 8 went down.
    if (outcome.pocketed.contains(eightBall) && !wasBreak) {
      final winner = wasOnEightBall && foul == null
          ? _currentPlayer
          : _currentPlayer.other;
      _winner = winner;
      _pocketed.addAll(outcome.pocketed.where((id) => id != cueBall));
      _gamesWon.update(winner, (games) => games + 1, ifAbsent: () => 1);
      _lastFoul = foul;
      _ballInHand = false;
      return;
    }

    // An 8-ball that drops on the break goes back on the table, so it is never
    // counted as down.
    _pocketed.addAll(
      outcome.pocketed.where((id) => id != cueBall && id != eightBall),
    );
    // Nothing on the break was aimed, so the table stays open after it.
    if (foul == null && !wasBreak) _assignGroups(outcome);

    final keepsTable =
        foul == null &&
        (wasBreak ? outcome.pocketed.isNotEmpty : _pocketedOwnGroup(outcome));
    _lastFoul = foul;
    _ballInHand = foul != null;
    if (!keepsTable) _currentPlayer = _currentPlayer.other;
  }

  /// Which foul, if any, this shot committed.
  ///
  /// [onEightBall] is whether the shooter had cleared their group *before* this
  /// shot, which is what makes the 8-ball a legal first contact.
  PoolFoul? _foulFor(ShotOutcome outcome, {required bool onEightBall}) {
    if (outcome.cuePocketed) return PoolFoul.scratch;

    final struck = outcome.firstBallStruck;
    if (struck == null) return PoolFoul.noContact;

    final group = _groups[_currentPlayer];
    if (group == null) {
      // On an open table any object ball is a legal first contact — except the
      // 8-ball, which is never legal to hit first before groups are assigned.
      if (struck == eightBall) return PoolFoul.wrongBallFirst;
    } else {
      // Once you have a group you must hit it first — unless you are on the
      // 8-ball, in which case the 8-ball is your legal first contact.
      final legalFirst = onEightBall ? <int>{eightBall} : group.ids;
      if (!legalFirst.contains(struck)) return PoolFoul.wrongBallFirst;
    }

    // Hitting the right ball and then letting everything die mid-table is
    // still a foul: something must be pocketed or reach a cushion.
    // A weak break is let off: it costs the breaker only their turn.
    if (!_isBreak && outcome.pocketed.isEmpty && !outcome.railContacted) {
      return PoolFoul.noRail;
    }
    return null;
  }

  /// Claim groups on the first legal pot on an open table.
  ///
  /// If the shot dropped balls from both groups the table stays open — there is
  /// no basis for choosing, and guessing would hand someone a group they never
  /// earned.
  void _assignGroups(ShotOutcome outcome) {
    if (_groups.isNotEmpty) return;

    final solids = outcome.pocketed.where(BallGroup.solids.ids.contains).length;
    final stripes = outcome.pocketed
        .where(BallGroup.stripes.ids.contains)
        .length;
    if (solids == 0 && stripes == 0) return;
    if (solids > 0 && stripes > 0) return;

    final claimed = solids > 0 ? BallGroup.solids : BallGroup.stripes;
    _groups[_currentPlayer] = claimed;
    _groups[_currentPlayer.other] = claimed.other;
  }

  /// Whether the shooter pocketed a ball that entitles them to shoot again.
  bool _pocketedOwnGroup(ShotOutcome outcome) {
    final group = _groups[_currentPlayer];
    if (group == null) {
      // Table was open: any object ball keeps the table.
      return outcome.pocketed.any((id) => id != cueBall && id != eightBall);
    }
    return outcome.pocketed.any(group.ids.contains);
  }
}
