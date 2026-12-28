import 'package:bluetooth_connected_gaming/games/pool/pool_art.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_power_control.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_rules_engine.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_tip_control.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:bluetooth_connected_gaming/shell/widgets/glass.dart';
import 'package:flutter/material.dart';

/// Everything drawn round the Pool table: both players and the balls they have
/// left along the top, what just happened along the bottom, and a card over the
/// table when the game ends (#23).
///
/// Pure presentation — it takes the current [PoolGameState] and player names,
/// so it can be tested without the Flame game loop or a transport.
class PoolHud extends StatelessWidget {
  const PoolHud({
    required this.state,
    required this.onRematch,
    required this.onLeave,
    this.localSeat,
    this.hostName = 'Player 1',
    this.guestName = 'Player 2',
    this.canShoot = false,
    this.onPull,
    this.onRelease,
    this.onCancelPull,
    this.hint,
    this.art,
    super.key,
  });

  static const double _barHeight = GlassButton.size;

  /// The space the bars need, so that the table can keep clear of them.
  static EdgeInsets insetsFor(EdgeInsets screen) => EdgeInsets.only(
    top: screen.top + _barHeight + NearPlaySpacing.sm,
    bottom:
        _bottomMargin(screen) + PoolTipControl.diameter + NearPlaySpacing.sm,
  );

  /// Nothing sits in the middle of the bottom bar, so it may reach down beside
  /// the home indicator.
  static double _bottomMargin(EdgeInsets screen) =>
      screen.bottom > NearPlaySpacing.xxl
      ? NearPlaySpacing.margin
      : screen.bottom + NearPlaySpacing.md;

  /// Whose turn it is, and whether anyone has won.
  final PoolGameState state;

  /// Start the next game.
  final VoidCallback onRematch;

  /// Go back to the other games.
  final VoidCallback onLeave;

  /// Which seat this device plays, or null in local pass-and-play where one
  /// device plays both.
  final PoolPlayer? localSeat;

  /// Display name for the host (Player 1).
  final String hostName;

  /// Display name for the joiner (Player 2).
  final String guestName;

  /// Whether the player holding this device may shoot now.
  final bool canShoot;

  /// The cue being drawn back, let go, and put back without shooting. See
  /// [PoolPowerControl].
  final ValueChanged<double>? onPull;
  final VoidCallback? onRelease;
  final VoidCallback? onCancelPull;

  /// Shown along the bottom when there is nothing more pressing to say.
  final String? hint;

  /// Draws the balls. Without it their places stay empty.
  final PoolArt? art;

  String _name(PoolPlayer player) =>
      player == PoolPlayer.one ? hostName : guestName;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.paddingOf(context);
    return Stack(
      children: <Widget>[
        Positioned(
          top: screen.top,
          left: NearPlaySpacing.lg,
          right: NearPlaySpacing.lg,
          height: _barHeight,
          child: Row(
            children: <Widget>[
              GlassButton(
                icon: Icons.close,
                label: 'Leave game',
                onPressed: onLeave,
              ),
              const SizedBox(width: NearPlaySpacing.sm),
              Expanded(child: _players()),
            ],
          ),
        ),
        if (!state.isGameOver)
          Positioned(
            left: NearPlaySpacing.lg,
            right:
                NearPlaySpacing.lg +
                PoolTipControl.diameter +
                NearPlaySpacing.md,
            bottom: _bottomMargin(screen),
            child: PoolPowerControl(
              text: _foulLine ?? hint,
              enabled: canShoot,
              onPull: (power) => onPull?.call(power),
              onRelease: () => onRelease?.call(),
              onCancel: () => onCancelPull?.call(),
            ),
          ),
        if (state.isGameOver)
          _WinnerCard(
            title: _winnerTitle,
            reason: _endReason,
            score: <(String, int)>[
              for (final player in PoolPlayer.values)
                (_subject(player), state.gamesWonBy(player)),
            ],
            art: art,
            onRematch: onRematch,
          ),
      ],
    );
  }

  Widget _players() {
    return Glass(
      borderRadius: BorderRadius.circular(_barHeight / 2),
      child: Padding(
        padding: const EdgeInsets.all(NearPlaySpacing.xs),
        child: Row(
          children: <Widget>[
            for (final player in PoolPlayer.values)
              Expanded(
                child: _Seat(
                  label: _seatLabel(player),
                  description: _groupLine(player),
                  isShooting:
                      player == state.currentPlayer && !state.isGameOver,
                  remaining: state.remainingFor(player),
                  gamesWon: _isRematch ? state.gamesWonBy(player) : null,
                  art: art,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Whether there is a match score worth showing.
  bool get _isRematch =>
      PoolPlayer.values.any((player) => state.gamesWonBy(player) > 0);

  /// In a two-device match the bar is about *you*, not about a seat number — a
  /// player should not have to remember which one they are.
  String _seatLabel(PoolPlayer player) {
    if (player != localSeat) return _name(player);
    return player == state.currentPlayer ? 'Your shot' : 'You';
  }

  /// Names [player] as the reader should see them.
  String _subject(PoolPlayer player) =>
      player == localSeat ? 'You' : _name(player);

  /// What the last shot did wrong, and what that gives the player to shoot.
  String? get _foulLine {
    final foul = state.lastFoul;
    if (foul == null) return null;
    final offender = _subject(state.currentPlayer.other);
    final what = switch (foul) {
      PoolFoul.scratch => '$offender potted the cue ball.',
      PoolFoul.noContact => '$offender hit nothing.',
      PoolFoul.wrongBallFirst => '$offender hit the wrong ball first.',
      PoolFoul.noRail => 'No ball reached a cushion.',
    };
    return state.currentPlayer.other == localSeat
        ? 'Foul: $what'
        : 'Foul: $what Drag the cue ball to move it.';
  }

  /// Which balls [player] is on, in words.
  String _groupLine(PoolPlayer player) {
    final remaining = state.remainingFor(player);
    if (remaining == null) return '${_subject(player)}: any ball';
    if (remaining.first == PoolRulesEngine.eightBall) {
      return '${_subject(player)}: on the 8-ball';
    }
    final group = state.groupFor(player)!.name;
    return '${_subject(player)}: $group, ${remaining.length} left';
  }

  /// Why the game ended, when it was not a clean win.
  String? get _endReason {
    final shooter = state.currentPlayer;
    if (state.winner == shooter) return null;
    return state.lastFoul == null
        ? '${_subject(shooter)} potted the 8-ball too early.'
        : '${_subject(shooter)} potted the 8-ball on a foul.';
  }

  String get _winnerTitle {
    final winner = state.winner!;
    final seat = localSeat;
    if (seat == null) return '${_name(winner)} wins';
    return winner == seat ? 'You win' : '${_name(winner)} wins';
  }
}

/// The seven balls of a group, with an empty place for each one potted, so that
/// the rest stay where they were.
List<int> _traySlots(List<int> remaining) {
  final lowest = remaining.first;
  if (lowest == PoolRulesEngine.eightBall) return remaining;
  final first = lowest < PoolRulesEngine.eightBall
      ? 1
      : PoolRulesEngine.eightBall + 1;
  return <int>[for (var i = 0; i < 7; i++) first + i];
}

/// One player's half of the bar. The player to shoot has the white one.
class _Seat extends StatelessWidget {
  const _Seat({
    required this.label,
    required this.description,
    required this.isShooting,
    required this.remaining,
    required this.gamesWon,
    required this.art,
  });

  static const double _ballsHeight = 17;

  final String label;
  final String description;
  final bool isShooting;
  final List<int>? remaining;

  /// Games won in this match, or null before anyone has won one.
  final int? gamesWon;

  final PoolArt? art;

  @override
  Widget build(BuildContext context) {
    final remaining = this.remaining;
    return Semantics(
      container: true,
      label: <String>[
        description,
        if (isShooting) 'to shoot',
        if (gamesWon case final won?) 'games won: $won',
      ].join(', '),
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        decoration: BoxDecoration(
          color: isShooting ? NearPlayColors.canvas : const Color(0x00FFFFFF),
          borderRadius: BorderRadius.circular(PoolHud._barHeight / 2),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.15,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      label,
                      style: NearPlayText.caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (gamesWon case final won?)
                    Text('$won', style: NearPlayText.caption),
                ],
              ),
              if (remaining == null)
                Text(
                  'Any ball',
                  style: NearPlayText.caption.copyWith(
                    fontWeight: FontWeight.w400,
                  ),
                )
              else
                CustomPaint(
                  size: const Size(double.infinity, _ballsHeight),
                  painter: _BallsPainter(remaining, art),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BallsPainter extends CustomPainter {
  const _BallsPainter(this.ids, this.art);

  static final Paint _emptyPlace = Paint()..color = const Color(0x1F000000);

  final List<int> ids;
  final PoolArt? art;

  @override
  void paint(Canvas canvas, Size size) {
    // Seven fit side by side, however many are left.
    final diameter = (size.width / 7).clamp(0.0, size.height);
    for (final (i, id) in _traySlots(ids).indexed) {
      final center = Offset(diameter * (i + 0.5), size.height / 2);
      if (ids.contains(id)) {
        art?.paintBall(canvas, id, center, diameter / 2 - 0.5);
      } else {
        canvas.drawCircle(center, diameter / 2 - 2, _emptyPlace);
      }
    }
  }

  @override
  bool shouldRepaint(_BallsPainter oldDelegate) =>
      oldDelegate.ids != ids || oldDelegate.art != art;
}

class _WinnerCard extends StatelessWidget {
  const _WinnerCard({
    required this.title,
    required this.reason,
    required this.score,
    required this.onRematch,
    required this.art,
  });

  static const double _ballDiameter = 72;

  final String title;
  final String? reason;

  /// Each player's name and the games they have won.
  final List<(String, int)> score;

  final VoidCallback onRematch;
  final PoolArt? art;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(NearPlaySpacing.xxl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Glass(
            color: NearPlayColors.sheet,
            borderRadius: NearPlayRadius.sheetBorder,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(NearPlaySpacing.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: CustomPaint(
                      size: const Size.square(_ballDiameter),
                      painter: _EightBallPainter(art),
                    ),
                  ),
                  const SizedBox(height: NearPlaySpacing.lg),
                  Text(
                    title,
                    style: NearPlayText.title,
                    textAlign: TextAlign.center,
                  ),
                  if (reason case final reason?)
                    Text(
                      reason,
                      style: NearPlayText.body,
                      textAlign: TextAlign.center,
                    ),
                  const SizedBox(height: NearPlaySpacing.lg),
                  Row(
                    children: <Widget>[
                      for (final (name, won) in score)
                        Expanded(child: _Score(name, won)),
                    ],
                  ),
                  const SizedBox(height: NearPlaySpacing.margin),
                  FilledButton(
                    onPressed: onRematch,
                    child: const Text('Rematch'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A player and the games they have won in this match.
class _Score extends StatelessWidget {
  const _Score(this.name, this.won);

  final String name;
  final int won;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Column(
        children: <Widget>[
          Text('$won', style: NearPlayText.title),
          Text(
            name,
            style: NearPlayText.detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// The ball every game ends on.
class _EightBallPainter extends CustomPainter {
  const _EightBallPainter(this.art);

  final PoolArt? art;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    art
      ?..paintBallShadow(canvas, center, radius * 0.85)
      ..paintBall(canvas, PoolRulesEngine.eightBall, center, radius);
  }

  @override
  bool shouldRepaint(_EightBallPainter oldDelegate) => oldDelegate.art != art;
}
