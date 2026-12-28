import 'dart:async';
import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/core/peer_message.dart';
import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection.dart';
import 'package:bluetooth_connected_gaming/games/pool/net/pool_net_codec.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_frame.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_game.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_request.dart';
import 'package:flutter/foundation.dart';

/// Connects a [PoolGame] to a live [GameSession] (#14, #20, #21).
///
/// This is the only place Pool knows a network exists. The host publishes its
/// authoritative snapshots and applies the requests it is sent; the client
/// renders what arrives and sends its requests up. Neither side's game logic
/// changes shape — the binding just moves the callbacks `PoolGame` already
/// exposes onto the transport.
///
/// **Broadcast cadence.** The simulation steps at 60 Hz, but a `state` frame is
/// a few hundred bytes and a BLE link at an unnegotiated MTU moves roughly 20
/// bytes a packet. Broadcasting every step would queue frames faster than the
/// radio drains them and the client would fall progressively further behind.
/// The host therefore sends at most [broadcastHz] times a second, and only when
/// something has changed. It never holds back the frame that starts or ends a
/// shot, so the two devices agree on the final position and whose turn it is.
/// `PoolPlayback` fills in the movement between frames.
class PoolNetworkBinding {
  PoolNetworkBinding({
    required GameSession session,
    required PoolGame game,
    this.broadcastHz = 30,
  }) : _session = session,
       _game = game {
    _incomingSub = _session.transport.incoming.listen(
      _onMessage,
      onError: _onTransportError,
    );
    _connectionNotifier.value = _session.transport.state;
    _connectionSub = _session.transport.connectionState.listen(
      (state) => _connectionNotifier.value = state,
    );

    if (_session.isHost) {
      _game.onFrame = _onHostFrame;
    } else {
      _game.onRequest = _onClientRequest;
      // The host's first frame may have gone out before this screen opened.
      _game.sync();
    }
  }

  /// The most authoritative frames a second the host sends.
  final int broadcastHz;

  final GameSession _session;
  final PoolGame _game;

  final ValueNotifier<PeerConnectionState> _connectionNotifier =
      ValueNotifier<PeerConnectionState>(PeerConnectionState.connected);

  StreamSubscription<PeerMessage>? _incomingSub;
  StreamSubscription<PeerConnectionState>? _connectionSub;

  PoolFrame? _lastSent;
  double _ballHit = 0;
  double _cushionHit = 0;

  /// Whether something for the host to look at is being sent, and what it
  /// should see after that.
  bool _isShowing = false;
  (PoolRequest, int)? _nextToShow;

  bool _isDisposed = false;

  /// Live link state, so the game can show the connection-lost overlay (#28).
  ValueListenable<PeerConnectionState> get connection => _connectionNotifier;

  /// Number of peer messages rejected as unusable, for diagnostics.
  int get rejectedMessageCount => _rejected;
  int _rejected = 0;

  void _onHostFrame(PoolFrame frame) {
    // A frame that is skipped still has to be heard.
    _ballHit = math.max(_ballHit, frame.ballHit);
    _cushionHit = math.max(_cushionHit, frame.cushionHit);

    final last = _lastSent;
    // Rules changes, the table starting or stopping and the cue being let go
    // are the frames that must not wait: they are what the other player reacts
    // to.
    final isUrgent =
        last == null ||
        frame.gameState != last.gameState ||
        frame.moving != last.moving ||
        frame.cue?.released != last.cue?.released;
    if (!isUrgent) {
      final isDue = frame.clock - last.clock >= 1 / broadcastHz - 0.001;
      final hasChanged =
          frame.answered != last.answered ||
          frame.snapshot != last.snapshot ||
          frame.cue != last.cue;
      if (!isDue || !hasChanged) return;
    }

    _lastSent = frame;
    final payload = encodePoolFrame(
      PoolFrame(
        clock: frame.clock,
        snapshot: frame.snapshot,
        gameState: frame.gameState,
        moving: frame.moving,
        answered: frame.answered,
        cue: frame.cue,
        ballHit: _ballHit,
        cushionHit: _cushionHit,
      ),
    );
    _ballHit = _cushionHit = 0;
    unawaited(_send(MessageType.state, payload));
  }

  void _onClientRequest(PoolRequest request, int number) {
    final isOnlyForShow = switch (request) {
      AimRequest() => true,
      PlaceCueRequest(:final isCarrying) => isCarrying,
      _ => false,
    };
    if (!isOnlyForShow) {
      _nextToShow = null;
      unawaited(_sendRequest(request, number));
    } else if (_isShowing) {
      // Only the latest is worth sending. On a slow link the rest would queue
      // up in front of the shot.
      _nextToShow = (request, number);
    } else {
      unawaited(_show(request, number));
    }
  }

  Future<void> _show(PoolRequest request, int number) async {
    _isShowing = true;
    await _sendRequest(request, number);
    _isShowing = false;
    final next = _nextToShow;
    _nextToShow = null;
    if (next != null && !_isDisposed) await _show(next.$1, next.$2);
  }

  Future<void> _sendRequest(PoolRequest request, int number) =>
      _send(MessageType.input, encodePoolRequest(request, number));

  void _onMessage(PeerMessage message) {
    if (_session.isHost) {
      if (message.type != MessageType.input.wire) return;
      final request = decodePoolRequest(message.payload);
      final number = decodeRequestNumber(message.payload);
      if (request == null || number == null) {
        _rejected++;
        return;
      }
      // The game re-checks that the request is allowed before acting on it.
      _game.applyRemoteRequest(request, number: number);
      return;
    }

    if (message.type != MessageType.state.wire) return;
    final frame = decodePoolFrame(message.payload);
    if (frame == null) {
      // A state frame that fails validation is dropped, not clamped: a client
      // that patched up a bad frame would render a table its host never had.
      _rejected++;
      return;
    }
    _game.applyRemoteFrame(frame);
  }

  Future<void> _send(MessageType type, Map<String, Object?> payload) async {
    try {
      await _session.transport.send(type, payload);
    } on PeerConnectionClosed {
      if (_isDisposed) return;
      // The link dropped; the connection listener drives the UI response.
      _connectionNotifier.value = PeerConnectionState.disconnected;
    }
  }

  void _onTransportError(Object error, StackTrace stackTrace) {
    _connectionNotifier.value = PeerConnectionState.disconnected;
  }

  /// Stop listening and detach from the game.
  Future<void> dispose() async {
    _isDisposed = true;
    _game
      ..onFrame = null
      ..onRequest = null;
    await _incomingSub?.cancel();
    await _connectionSub?.cancel();
    _connectionNotifier.dispose();
  }
}
