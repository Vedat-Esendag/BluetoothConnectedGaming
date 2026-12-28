import 'dart:async';

import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection.dart';
import 'package:bluetooth_connected_gaming/games/pool/net/pool_network_binding.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_art.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_game.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_hud.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_input.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_rules_engine.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_tip_control.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:bluetooth_connected_gaming/shell/widgets/connection_overlay.dart';
import 'package:flame/game.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The playable Pool widget: the Flame board, slingshot drag input, and the
/// turn/winner HUD.
///
/// One widget serves all three modes. With no [session] it is local
/// pass-and-play; with one it is host or client, and the only difference the
/// widget itself makes is that a networked game is wrapped in the
/// connection-lost overlay and its controls are gated by whose turn it is.
class PoolGameWidget extends StatefulWidget {
  const PoolGameWidget({this.session, super.key});

  /// The live session, or null for local pass-and-play.
  final GameSession? session;

  @override
  State<PoolGameWidget> createState() => _PoolGameWidgetState();
}

class _PoolGameWidgetState extends State<PoolGameWidget> {
  late final PoolGame _game = PoolGame(mode: _mode);
  PoolNetworkBinding? _binding;

  Offset _dragStart = Offset.zero;
  bool _isPlacing = false;
  Offset _tip = Offset.zero;
  PoolArt? _art;
  bool _hasShot = false;

  /// How hard the shot being dragged out is, or null when none is.
  double? _power;

  PoolMode get _mode {
    final session = widget.session;
    if (session == null) return PoolMode.local;
    return session.isHost ? PoolMode.host : PoolMode.client;
  }

  @override
  void initState() {
    super.initState();
    final session = widget.session;
    if (session != null) {
      _binding = PoolNetworkBinding(session: session, game: _game);
    }
    unawaited(_loadArt());
  }

  Future<void> _loadArt() async {
    final art = await PoolArt.load();
    if (!mounted) return art.dispose();
    setState(() => _game.art = _art = art);
  }

  @override
  void dispose() {
    unawaited(_binding?.dispose());
    _game.stateNotifier.dispose();
    _art?.dispose();
    super.dispose();
  }

  /// Leave the table, asking first if that ends a match someone is still in.
  Future<void> _leave() async {
    final session = widget.session;
    final isLive =
        session != null &&
        session.transport.state == PeerConnectionState.connected &&
        !_game.gameState.isGameOver;
    if (isLive) {
      final isSure = await showCupertinoDialog<bool>(
        context: context,
        barrierDismissible: true,
        builder: (context) => CupertinoAlertDialog(
          title: const Text('Leave this game?'),
          content: Text(
            'It ends for ${session.remotePlayerName} too.',
          ),
          actions: <Widget>[
            CupertinoDialogAction(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Keep Playing'),
            ),
            CupertinoDialogAction(
              isDestructiveAction: true,
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Leave'),
            ),
          ],
        ),
      );
      if (isSure != true) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  void _onPanStart(DragStartDetails details) {
    _dragStart = details.localPosition;
    final (x, y) = _game.viewport.toTable(details.localPosition);
    _isPlacing = _game.startPlacing(x, y);
  }

  void _onPanUpdate(DragUpdateDetails details, double maxDrag) {
    if (_isPlacing) {
      final (x, y) = _game.viewport.toTable(details.localPosition);
      _game.movePlacing(x, y);
      return;
    }
    setState(() {
      _game.aim = shotFromDrag(
        details.localPosition - _dragStart,
        viewport: _game.viewport,
        maxDragDistance: maxDrag,
      )?.struckAt(side: _tip.dx, height: _tip.dy);
      _power = _game.aim?.power;
    });
  }

  void _onPanEnd(DragEndDetails _) {
    if (_isPlacing) {
      _game.endPlacing();
      return;
    }
    // Taken from the control again: the tip may have moved since the last drag.
    _game
      ..aim = _game.aim?.struckAt(side: _tip.dx, height: _tip.dy)
      ..strike();
    if (_game.aim == null) return;
    unawaited(HapticFeedback.mediumImpact());
    setState(() {
      _power = null;
      _tip = Offset.zero;
      _hasShot = true;
    });
  }

  /// How to shoot, until the player has done it once.
  String? get _hint =>
      _hasShot || !_game.canShoot ? null : 'Drag back to aim. Let go to shoot.';

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final insets = PoolHud.insetsFor(MediaQuery.paddingOf(context));
    _game.insets = insets;
    final board = LayoutBuilder(
      builder: (context, constraints) {
        final maxDrag = constraints.biggest.shortestSide * 0.4;
        return Stack(
          children: <Widget>[
            Listener(
              // A drag the system interrupts, by a call say, still ends in
              // onPanEnd. Dropping the shot first keeps it from being played.
              onPointerCancel: (_) => setState(() {
                _game.cancelGesture();
                _power = null;
              }),
              child: GestureDetector(
                // Measure from where the finger landed, not from where the drag
                // was recognised, so the cue ball can be picked up precisely.
                dragStartBehavior: DragStartBehavior.down,
                onPanStart: _onPanStart,
                onPanUpdate: (details) => _onPanUpdate(details, maxDrag),
                onPanEnd: _onPanEnd,
                child: GameWidget(game: _game),
              ),
            ),
            Positioned(
              right: NearPlaySpacing.lg,
              bottom:
                  insets.bottom - PoolTipControl.diameter - NearPlaySpacing.sm,
              child: PoolTipControl(
                tip: _tip,
                art: _art,
                onChanged: (tip) => setState(() => _tip = tip),
              ),
            ),
            Positioned.fill(
              child: ValueListenableBuilder<PoolGameState>(
                valueListenable: _game.stateNotifier,
                builder: (context, state, _) => PoolHud(
                  state: state,
                  onRematch: _game.rematch,
                  onLeave: () => unawaited(_leave()),
                  localSeat: _mode == PoolMode.local ? null : _game.localSeat,
                  hostName: session?.isHost ?? true
                      ? session?.localPlayerName ?? 'Player 1'
                      : session?.remotePlayerName ?? 'Player 1',
                  guestName: session?.isHost ?? true
                      ? session?.remotePlayerName ?? 'Player 2'
                      : session?.localPlayerName ?? 'Player 2',
                  power: _power,
                  hint: _hint,
                  art: _art,
                ),
              ),
            ),
          ],
        );
      },
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      // Aiming from the left edge must not swipe the game away, so the only way
      // out is to ask.
      child: PopScope<void>(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_leave());
        },
        // Scaffold makes the game self-contained: it is pushed as a bare route,
        // so it must provide its own Material ancestor for the HUD.
        child: Scaffold(
          backgroundColor: PoolArt.floor,
          body: session == null
              ? board
              : ConnectionOverlay(session: session, child: board),
        ),
      ),
    );
  }
}
