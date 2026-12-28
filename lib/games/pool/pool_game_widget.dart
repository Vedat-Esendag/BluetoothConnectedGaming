import 'dart:async';
import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection.dart';
import 'package:bluetooth_connected_gaming/games/pool/net/pool_network_binding.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_aim.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_art.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_feedback.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_game.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_hud.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_rules_engine.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_tip_control.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:bluetooth_connected_gaming/shell/widgets/connection_overlay.dart';
import 'package:flame/game.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The playable Pool widget: the Flame board, the cue's controls, and the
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
  late final PoolGame _game = PoolGame(
    mode: _mode,
    // Two devices toss for the first break; on one, the players decide.
    breaker: _mode == PoolMode.host && math.Random().nextBool()
        ? PoolPlayer.two
        : PoolPlayer.one,
  );
  PoolNetworkBinding? _binding;

  /// The finger on the table, or null when there is none. Others are ignored.
  int? _finger;
  Offset _fingerStart = Offset.zero;
  Offset _fingerNow = Offset.zero;
  Duration _fingerTime = Duration.zero;
  Duration _fingerStartTime = Duration.zero;
  bool _isPlacing = false;
  bool _hasTurned = false;

  final PoolFeedback _feedback = PoolFeedback();
  PoolArt? _art;
  bool _hasShot = false;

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
      _game.canShootNotifier.addListener(() {
        if (_game.canShoot) _feedback.yourTurn();
      });
    }
    _game.onTableEvent = _feedback.play;
    unawaited(_feedback.load());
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
    _game.canShootNotifier.dispose();
    _feedback.dispose();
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

  /// How far a finger may stray and still have tapped.
  static const double _tapSlop = 10;
  static const Duration _longestTap = Duration(milliseconds: 300);

  // Raw pointers rather than a gesture recogniser: that would swallow the first
  // few millimetres of a drag, which are the ones that matter for a fine aim.
  void _onFingerDown(PointerDownEvent event) {
    if (_finger != null) return;
    _finger = event.pointer;
    _fingerStart = _fingerNow = event.localPosition;
    _fingerStartTime = _fingerTime = event.timeStamp;
    _hasTurned = false;
    final (x, y) = _game.viewport.toTable(event.localPosition);
    _isPlacing = _game.startPlacing(x, y);
  }

  void _onFingerMove(PointerMoveEvent event) {
    if (event.pointer != _finger) return;
    final from = _fingerNow;
    final elapsed = event.timeStamp - _fingerTime;
    _fingerNow = event.localPosition;
    _fingerTime = event.timeStamp;
    if (_isPlacing) {
      final (x, y) = _game.viewport.toTable(event.localPosition);
      _game.movePlacing(x, y);
      return;
    }
    _hasTurned |= (_fingerNow - _fingerStart).distance > _tapSlop;
    final cue = _game.snapshot.balls.first;
    _game.turnAim(
      turnFromDrag(
        pivot: _game.viewport.toScreen(cue.x, cue.y),
        from: from,
        to: _fingerNow,
        elapsed: elapsed,
      ),
    );
  }

  void _onFingerUp(PointerUpEvent event) {
    if (event.pointer != _finger) return;
    _finger = null;
    if (_isPlacing) {
      _game.endPlacing();
      return;
    }
    if (_hasTurned || event.timeStamp - _fingerStartTime > _longestTap) return;
    final (x, y) = _game.viewport.toTable(event.localPosition);
    _game.pointAim(x, y);
  }

  void _onFingerCancel(PointerCancelEvent event) {
    if (event.pointer != _finger) return;
    _finger = null;
    if (_isPlacing) _game.cancelGesture();
  }

  void _onRelease() {
    if (_game.power == 0) return;
    setState(() {
      _game.strike();
      _hasShot = true;
    });
  }

  /// What the bar says when there is no foul to explain.
  String? get _hint {
    final session = widget.session;
    final state = _game.gameState;
    if (!_game.canShoot) {
      final isWaiting =
          session != null && state.currentPlayer != _game.localSeat;
      return isWaiting ? '${session.remotePlayerName} is up.' : null;
    }
    if (!_hasShot) {
      return state.isBreak
          ? 'Your break. Drag the table to aim, or the cue ball to move it.'
          : 'Drag the table to aim, then pull the cue back.';
    }
    return state.isBreak ? 'Your break. Drag the cue ball to move it.' : null;
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final insets = PoolHud.insetsFor(MediaQuery.paddingOf(context));
    _game.insets = insets;
    final board = Stack(
      children: <Widget>[
        Listener(
          onPointerDown: _onFingerDown,
          onPointerMove: _onFingerMove,
          onPointerUp: _onFingerUp,
          onPointerCancel: _onFingerCancel,
          child: GameWidget(game: _game),
        ),
        Positioned(
          right: NearPlaySpacing.lg,
          bottom: insets.bottom - PoolTipControl.diameter - NearPlaySpacing.sm,
          child: PoolTipControl(
            tip: _game.tip,
            art: _art,
            onChanged: (tip) => setState(() => _game.tip = tip),
          ),
        ),
        Positioned.fill(
          child: ListenableBuilder(
            listenable: Listenable.merge(<Listenable>[
              _game.stateNotifier,
              _game.canShootNotifier,
            ]),
            builder: (context, _) => PoolHud(
              state: _game.stateNotifier.value,
              canShoot: _game.canShoot,
              onPull: (power) => _game.power = power,
              onRelease: _onRelease,
              onCancelPull: () => _game.power = 0,
              onRematch: _game.rematch,
              onLeave: () => unawaited(_leave()),
              localSeat: _mode == PoolMode.local ? null : _game.localSeat,
              hostName: session?.isHost ?? true
                  ? session?.localPlayerName ?? 'Player 1'
                  : session?.remotePlayerName ?? 'Player 1',
              guestName: session?.isHost ?? true
                  ? session?.remotePlayerName ?? 'Player 2'
                  : session?.localPlayerName ?? 'Player 2',
              hint: _hint,
              art: _art,
            ),
          ),
        ),
      ],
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
