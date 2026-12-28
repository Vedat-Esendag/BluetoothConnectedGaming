import 'dart:async';

import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_action.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_claim_picker.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_controller.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_die.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_hand.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_match.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_view.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:bluetooth_connected_gaming/shell/widgets/connection_overlay.dart';
import 'package:flutter/material.dart';

/// Pass the Cup on one phone. Everything shown comes from this player's own
/// [CupView], so the screen cannot give away dice it was never given.
class CupScreen extends StatefulWidget {
  const CupScreen({required this.session, this.match, super.key});

  final GameSession session;

  /// Replaces the host's match, so a test can fix the dice.
  final CupMatch? match;

  @override
  State<CupScreen> createState() => _CupScreenState();
}

class _CupScreenState extends State<CupScreen> {
  late final CupController _controller = CupController(
    widget.session,
    match: widget.match,
  );

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChange);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onChange() => setState(() {});

  void _showRules() {
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: NearPlayColors.surface,
        isScrollControlled: true,
        builder: (_) => const _Rules(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final view = _controller.view;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pass the Cup'),
        actions: <Widget>[
          IconButton(
            onPressed: _showRules,
            icon: const Icon(Icons.help_outline),
            tooltip: 'How to play',
          ),
        ],
      ),
      body: ConnectionOverlay(
        session: widget.session,
        child: SafeArea(
          child: view == null
              ? const Center(child: CircularProgressIndicator())
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(NearPlaySpacing.lg),
                  child: _Turn(
                    // A new step is a new decision, so old picks are dropped.
                    key: ValueKey<int>(view.step),
                    view: view,
                    friend: widget.session.remotePlayerName,
                    onAction: _controller.isWaiting ? null : _controller.act,
                  ),
                ),
        ),
      ),
    );
  }
}

/// One step of the match: what is going on, the dice, and what can be done.
class _Turn extends StatefulWidget {
  const _Turn({
    required this.view,
    required this.friend,
    required this.onAction,
    super.key,
  });

  final CupView view;
  final String friend;

  /// Null while the host has not answered the last action.
  final ValueChanged<CupAction>? onAction;

  @override
  State<_Turn> createState() => _TurnState();
}

class _TurnState extends State<_Turn> {
  final Set<int> _picked = <int>{};

  CupView get _view => widget.view;

  bool get _canReroll =>
      _view.phase == CupPhase.holding &&
      _view.isMyTurn &&
      _view.rerolled == 0 &&
      widget.onAction != null;

  void _toggle(int die) => setState(() {
    if (!_picked.remove(die)) _picked.add(die);
  });

  VoidCallback? _does(CupAction action) {
    final onAction = widget.onAction;
    return onAction == null ? null : () => onAction(action);
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final dice = _view.dice;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _LivesRow(view: _view, friend: widget.friend),
        const SizedBox(height: NearPlaySpacing.xl),
        Semantics(
          liveRegion: true,
          child: Text(
            _headline,
            style: NearPlayText.title,
            textAlign: TextAlign.center,
          ),
        ),
        if (detail != null) ...<Widget>[
          const SizedBox(height: NearPlaySpacing.sm),
          Text(
            detail,
            style: NearPlayText.body,
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: NearPlaySpacing.xl),
        Row(
          children: <Widget>[
            for (var i = 0; i < cupDiceCount; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(NearPlaySpacing.xs),
                  child: CupDie(
                    face: dice?[i],
                    selected: _picked.contains(i),
                    onTap: _canReroll ? () => _toggle(i) : null,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: NearPlaySpacing.sm),
        Text(
          dice == null ? 'The dice are hidden from you' : _handIn(dice),
          style: NearPlayText.caption,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: NearPlaySpacing.xl),
        ..._controls,
      ],
    );
  }

  String _handIn(List<int> dice) {
    final hand = CupHand.of(dice);
    return hand == null ? 'No two dice match' : _capitalize(hand.label);
  }

  String get _headline {
    final friend = widget.friend;
    final claim = _view.claim?.label;
    final mine = _view.isMyTurn;
    return switch (_view.phase) {
      CupPhase.holding when !mine => '$friend has the cup',
      CupPhase.holding when claim == null => 'You start: claim any hand',
      CupPhase.holding => 'Claim higher than $claim',
      CupPhase.answering when mine => '$friend claims $claim',
      CupPhase.answering => 'You claimed $claim',
      CupPhase.reveal => _outcome,
    };
  }

  String get _outcome {
    final winner = _view.winner;
    if (winner != null) {
      return winner == _view.viewer ? 'You win!' : '${widget.friend} wins';
    }
    return _view.roundLoser == _view.viewer
        ? 'You lose a life'
        : '${widget.friend} loses a life';
  }

  String? get _detail {
    final friend = widget.friend;
    final mine = _view.isMyTurn;
    final claim = _view.claim?.label;
    return switch (_view.phase) {
      CupPhase.holding when mine =>
        _view.rerolled == 0
            ? 'Tap the dice you want to re-roll, or keep them all.'
            : 'You re-rolled ${_diceCount(_view.rerolled)}.',
      CupPhase.holding when _view.rerolled > 0 =>
        'They re-rolled ${_diceCount(_view.rerolled)}.',
      CupPhase.holding => null,
      CupPhase.answering when mine =>
        'They re-rolled ${_diceCount(_view.rerolled)}.',
      CupPhase.answering => 'Waiting for $friend to believe you or call you.',
      CupPhase.reveal => _verdict(
        claimer: mine ? friend : 'You',
        claim: claim!,
        wasTrue: _view.claimWasTrue!,
      ),
    };
  }

  String _verdict({
    required String claimer,
    required String claim,
    required bool wasTrue,
  }) => wasTrue
      ? '$claimer claimed $claim, and the dice are at least that good.'
      : '$claimer claimed $claim. That was a lie.';

  List<Widget> get _controls {
    final onAction = widget.onAction;
    switch (_view.phase) {
      case CupPhase.holding when _view.isMyTurn:
        return <Widget>[
          if (_view.rerolled == 0) ...<Widget>[
            OutlinedButton(
              onPressed: _picked.isEmpty
                  ? null
                  : _does(Reroll(Set<int>.of(_picked))),
              child: Text(
                _picked.isEmpty
                    ? 'Re-roll'
                    : 'Re-roll ${_diceCount(_picked.length)}',
              ),
            ),
            const SizedBox(height: NearPlaySpacing.xl),
          ],
          CupClaimPicker(
            standing: _view.claim,
            onClaim: onAction == null ? null : (hand) => onAction(Claim(hand)),
          ),
        ];
      case CupPhase.answering when _view.isMyTurn:
        return <Widget>[
          if (_view.mustCall)
            const Text(
              'Nothing beats that, so you have to call it.',
              style: NearPlayText.body,
              textAlign: TextAlign.center,
            )
          else
            OutlinedButton(
              onPressed: _does(const Believe()),
              child: const Text('Believe it and take the cup'),
            ),
          const SizedBox(height: NearPlaySpacing.md),
          FilledButton(
            onPressed: _does(const CallLiar()),
            child: const Text('Call liar'),
          ),
        ];
      case CupPhase.reveal:
        return <Widget>[
          FilledButton(
            onPressed: _view.isReady ? null : _does(const Ready()),
            child: Text(
              _view.isReady
                  ? 'Waiting for ${widget.friend}'
                  : _view.winner == null
                  ? 'Next round'
                  : 'Play again',
            ),
          ),
        ];
      case CupPhase.holding || CupPhase.answering:
        return const <Widget>[];
    }
  }
}

String _diceCount(int count) => switch (count) {
  0 => 'no dice',
  1 => '1 die',
  _ => '$count dice',
};

String _capitalize(String text) => text[0].toUpperCase() + text.substring(1);

class _LivesRow extends StatelessWidget {
  const _LivesRow({required this.view, required this.friend});

  final CupView view;
  final String friend;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _Lives(name: 'You', lives: view.livesOf(view.viewer)),
        ),
        Expanded(
          child: _Lives(name: friend, lives: view.livesOf(view.viewer.other)),
        ),
      ],
    );
  }
}

class _Lives extends StatelessWidget {
  const _Lives({required this.name, required this.lives});

  final String name;
  final int lives;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$name: $lives of ${CupView.startingLives} lives',
      excludeSemantics: true,
      child: Column(
        children: <Widget>[
          Text(
            name,
            style: NearPlayText.subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: NearPlaySpacing.xs),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              for (var i = 0; i < CupView.startingLives; i++)
                Icon(
                  i < lives ? Icons.favorite : Icons.favorite_border,
                  color: i < lives
                      ? NearPlayColors.alert
                      : NearPlayColors.textMuted,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Rules extends StatelessWidget {
  const _Rules();

  static const String _text = '''
Only the player with the cup sees the dice.

Re-roll any of them once, or none. Your friend sees how many you re-rolled.

Claim a hand, true or not, and pass the cup.

Your friend believes you, takes the cup and must claim higher, or calls you a liar.

On a call the dice are shown. If they are at least as good as the claim, the caller loses a life. If not, the claimer does.

Hands from low to high: pair, two pairs, three, full house, four, five. Between two of the same kind, the higher number wins.

Lose three lives and you lose the match.''';

  @override
  Widget build(BuildContext context) {
    return const SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(NearPlaySpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text('How to play', style: NearPlayText.title),
            SizedBox(height: NearPlaySpacing.md),
            Text(_text, style: NearPlayText.body),
          ],
        ),
      ),
    );
  }
}
