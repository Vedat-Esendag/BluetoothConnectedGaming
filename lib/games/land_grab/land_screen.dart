import 'dart:async';

import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_board.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_controller.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_drawing.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_match.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_view.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:bluetooth_connected_gaming/shell/widgets/connection_overlay.dart';
import 'package:flutter/material.dart';

/// Land Grab on one phone. Everything shown comes from this player's own
/// [LandView] and their own drawing, so the screen cannot give away a loop it
/// was never given.
class LandScreen extends StatefulWidget {
  const LandScreen({required this.session, this.match, super.key});

  final GameSession session;

  /// Replaces the host's match, so a test can fix the maps.
  final LandMatch? match;

  @override
  State<LandScreen> createState() => _LandScreenState();
}

class _LandScreenState extends State<LandScreen> {
  /// The map has to stay big enough to draw on, so text grows only this far.
  static const double _maxTextScale = 1.3;

  late final LandController _controller = LandController(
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
        builder: (_) => const SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(NearPlaySpacing.xl),
            child: _Rules(),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final view = _controller.view;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Land Grab'),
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
          child: Padding(
            // Wide enough to keep a drawing finger off the back-swipe edge.
            padding: const EdgeInsets.fromLTRB(
              NearPlaySpacing.xl,
              0,
              NearPlaySpacing.xl,
              NearPlaySpacing.lg,
            ),
            child: view == null
                ? const Center(child: CircularProgressIndicator())
                : _phase(view),
          ),
        ),
      ),
    );
  }

  Widget _phase(LandView view) {
    final friend = widget.session.remotePlayerName;
    final readyButton = _ReadyButton(
      view: view,
      friend: friend,
      onReady: _controller.isWaiting ? null : _controller.ready,
    );
    if (view.phase == LandPhase.lobby) return _Lobby(button: readyButton);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: _maxTextScale,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _Score(view: view, friend: friend),
          const SizedBox(height: NearPlaySpacing.md),
          Expanded(
            child: view.phase == LandPhase.reveal
                ? _Reveal(view: view, friend: friend, button: readyButton)
                : LandDrawing(
                    // A new round is a new drawing and a new clock.
                    key: ValueKey<int>(view.round),
                    view: view,
                    friend: friend,
                    onLockIn: _controller.lockIn,
                  ),
          ),
        ],
      ),
    );
  }
}

class _Lobby extends StatelessWidget {
  const _Lobby({required this.button});

  final Widget button;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Expanded(child: SingleChildScrollView(child: _Rules())),
        const SizedBox(height: NearPlaySpacing.md),
        button,
      ],
    );
  }
}

/// Both loops and who took what.
class _Reveal extends StatelessWidget {
  const _Reveal({
    required this.view,
    required this.friend,
    required this.button,
  });

  final LandView view;
  final String friend;
  final Widget button;

  @override
  Widget build(BuildContext context) {
    final owners = view.result!.owners;
    final viewer = view.viewer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          liveRegion: true,
          child: Text(
            view.isOver ? _winner : _haul,
            style: NearPlayText.subtitle,
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: NearPlaySpacing.xs),
        Text(
          view.isOver ? '$_haul. $_shared' : _shared,
          style: NearPlayText.body,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: NearPlaySpacing.md),
        Expanded(
          child: LandBoard(
            map: view.map!,
            myLoop: view.loopOf(viewer),
            friendLoop: view.loopOf(viewer.other),
            mine: <int>{
              for (final (i, owner) in owners.indexed)
                if (owner == viewer) i,
            },
            theirs: <int>{
              for (final (i, owner) in owners.indexed)
                if (owner == viewer.other) i,
            },
          ),
        ),
        const SizedBox(height: NearPlaySpacing.md),
        button,
      ],
    );
  }

  String get _winner {
    final winner = view.winner;
    if (winner == null) return "It's a draw";
    return winner == view.viewer ? 'You win!' : '$friend wins';
  }

  String get _haul {
    final result = view.result!;
    final mine = result.coinsOf(view.viewer);
    final theirs = result.coinsOf(view.viewer.other);
    return 'You took $mine, $friend took $theirs';
  }

  /// What happened to the treasure inside both loops.
  String get _shared {
    final result = view.result!;
    if (view.loopOf(view.viewer) == null) return 'You drew no loop in time.';
    if (view.loopOf(view.viewer.other) == null) {
      return '$friend drew no loop in time.';
    }
    if (result.sharedCoins == 0) return 'No treasure was inside both loops.';
    final shorter = result.shorter;
    if (shorter == null) {
      return 'The loops were equally long, so nobody got what both circled.';
    }
    return shorter == view.viewer
        ? 'Your loop was shorter, so you got what both circled.'
        : "$friend's loop was shorter, so they got what both circled.";
  }
}

class _ReadyButton extends StatelessWidget {
  const _ReadyButton({
    required this.view,
    required this.friend,
    required this.onReady,
  });

  final LandView view;
  final String friend;

  /// Null while the host has not answered the last action.
  final VoidCallback? onReady;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: view.isDone ? null : onReady,
      child: Text(
        view.isDone
            ? 'Waiting for $friend'
            : view.phase == LandPhase.lobby
            ? 'Start'
            : view.isOver
            ? 'Play again'
            : 'Next round',
      ),
    );
  }
}

class _Score extends StatelessWidget {
  const _Score({required this.view, required this.friend});

  final LandView view;
  final String friend;

  @override
  Widget build(BuildContext context) {
    final viewer = view.viewer;
    return Row(
      children: <Widget>[
        Expanded(
          child: _Coins(
            name: 'You',
            coins: view.coinsOf(viewer),
            color: LandBoard.myColor,
          ),
        ),
        Text(
          'Round ${view.round + 1} of ${LandView.rounds}',
          style: NearPlayText.caption,
        ),
        Expanded(
          child: _Coins(
            name: friend,
            coins: view.coinsOf(viewer.other),
            color: LandBoard.friendColor,
          ),
        ),
      ],
    );
  }
}

class _Coins extends StatelessWidget {
  const _Coins({required this.name, required this.coins, required this.color});

  final String name;
  final int coins;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$name: $coins coins',
      excludeSemantics: true,
      child: Column(
        children: <Widget>[
          Text(
            name,
            style: NearPlayText.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text('$coins', style: NearPlayText.title.copyWith(color: color)),
        ],
      ),
    );
  }
}

class _Rules extends StatelessWidget {
  const _Rules();

  static const String _text = '''
You both see the same treasure map. Each treasure is worth 1, 2 or 3 coins.

You have 15 seconds to draw one loop around the treasure you want. Lift your finger and the loop closes itself. Draw again to change it.

Your friend cannot see your loop until you are both locked in.

Treasure inside only your loop is yours. Treasure inside both loops goes to the shorter loop, so grabbing everything is risky.

Most coins after five rounds wins.''';

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text('How to play', style: NearPlayText.title),
        SizedBox(height: NearPlaySpacing.md),
        Text(_text, style: NearPlayText.body),
      ],
    );
  }
}
