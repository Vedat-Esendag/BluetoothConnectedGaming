import 'package:bluetooth_connected_gaming/games/pool/pool_rules_engine.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:flutter/material.dart';

/// The overlay drawn on top of the Pool board: a turn indicator while the game
/// is ongoing, or a winner card when it ends (#23).
///
/// Pure presentation — it takes the current [PoolGameState] and player names,
/// so it can be tested without the Flame game loop or a transport.
class PoolHud extends StatelessWidget {
  const PoolHud({
    required this.state,
    required this.onRematch,
    this.localSeat,
    this.hostName = 'Player 1',
    this.guestName = 'Player 2',
    super.key,
  });

  /// Whose turn it is, and whether anyone has won.
  final PoolGameState state;

  /// Start the next game.
  final VoidCallback onRematch;

  /// Which seat this device plays, or null in local pass-and-play where one
  /// device plays both.
  final PoolPlayer? localSeat;

  /// Display name for the host (Player 1).
  final String hostName;

  /// Display name for the joiner (Player 2).
  final String guestName;

  String _name(PoolPlayer player) =>
      player == PoolPlayer.one ? hostName : guestName;

  /// In a two-device match the turn line is about *you*, not about a seat
  /// number — a player should not have to remember which one they are.
  String get _turnLabel {
    final seat = localSeat;
    if (seat == null) return '${_name(state.currentPlayer)}’s turn';
    return state.currentPlayer == seat
        ? 'Your turn'
        : 'Waiting for ${_name(state.currentPlayer)}';
  }

  @override
  Widget build(BuildContext context) {
    if (state.isGameOver) {
      return _WinnerCard(
        title: _winnerTitle,
        reason: _endReason,
        onRematch: onRematch,
      );
    }
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: IgnorePointer(
          child: Padding(
            padding: const EdgeInsets.all(NearPlaySpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Chip(label: Text(_turnLabel)),
                for (final line in <String?>[_foulLine, _groupLine])
                  if (line != null)
                    Text(
                      line,
                      style: NearPlayText.body,
                      textAlign: TextAlign.center,
                    ),
              ],
            ),
          ),
        ),
      ),
    );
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

  /// Which balls the player to shoot is on, or this device's own player in a
  /// two-device match.
  String? get _groupLine {
    final player = localSeat ?? state.currentPlayer;
    final remaining = state.remainingFor(player);
    if (remaining == null) return null;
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

class _WinnerCard extends StatelessWidget {
  const _WinnerCard({
    required this.title,
    required this.reason,
    required this.onRematch,
  });

  final String title;
  final String? reason;
  final VoidCallback onRematch;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(NearPlaySpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(title, style: NearPlayText.display),
              if (reason case final reason?)
                Text(
                  reason,
                  style: NearPlayText.body,
                  textAlign: TextAlign.center,
                ),
              const SizedBox(height: NearPlaySpacing.lg),
              FilledButton(
                onPressed: onRematch,
                child: const Text('Rematch'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
