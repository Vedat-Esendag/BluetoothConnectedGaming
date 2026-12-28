import 'dart:async';

import 'package:bluetooth_connected_gaming/core/peer_message.dart';
import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_action.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_loop.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_match.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_seat.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_view.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/net/land_codec.dart';
import 'package:flutter/foundation.dart';

/// Plays one side of a match over a [GameSession].
///
/// The host runs the [LandMatch] and sends the guest the guest's own view. A
/// locked-in loop stays in this object, on the phone it was drawn on, until the
/// host says that both are locked in.
class LandController extends ChangeNotifier {
  /// [match] replaces the host's match, so a test can fix the maps.
  LandController(this._session, {LandMatch? match})
    : _match = _session.isHost ? match ?? LandMatch() : null {
    // The connection overlay reports a failed link; there is nothing to add.
    _incoming = _session.transport.incoming.listen(
      _onMessage,
      onError: (Object _) {},
    );
    // The phones open the game at different moments. The host's first view may
    // arrive before the guest listens, so the guest asks for one as well.
    if (_session.isHost) {
      _publish();
    } else {
      unawaited(
        _send(MessageType.input, encodeLandRequest(const SyncRequest())),
      );
    }
  }

  /// How long the host gathers questions before answering with one view, so a
  /// flood of requests cannot become a flood of frames.
  static const Duration resyncDelay = Duration(milliseconds: 100);

  final GameSession _session;
  final LandMatch? _match;
  late final StreamSubscription<PeerMessage> _incoming;
  Timer? _resync;
  LandView? _view;
  bool _waiting = false;
  LandLoop? _lockedLoop;
  bool _owesLoop = false;
  Future<void> _lastView = Future<void>.value();

  /// What this player may see, or null until the host has sent it.
  LandView? get view => _view;

  /// Whether the guest's last action is still unanswered.
  bool get isWaiting => _waiting;

  /// Ready for the next round, or for a rematch.
  void ready() => _act(const Ready());

  /// Finish drawing with [loop], or with nothing if time ran out first. The
  /// other phone learns only that this player is done.
  void lockIn(LandLoop? loop) {
    final view = _view;
    if (view == null || view.phase != LandPhase.drawing || view.isDone) return;
    if (_waiting) return;
    _lockedLoop = loop;
    _owesLoop = true;
    _act(const LockIn());
  }

  void _act(LandAction action) {
    final view = _view;
    if (view == null || _waiting) return;
    final match = _match;
    if (match != null) {
      if (match.apply(LandSeat.host, action, step: view.step)) _publish();
      return;
    }
    // The host always answers, with the old view if it refuses.
    _waiting = true;
    notifyListeners();
    unawaited(
      _send(
        MessageType.input,
        encodeLandRequest(ActionRequest(action, step: view.step)),
      ),
    );
  }

  void _onMessage(PeerMessage message) {
    final match = _match;
    if (match == null) {
      if (message.type == MessageType.state.wire) _onView(message.payload);
    } else if (message.type == MessageType.input.wire) {
      _onRequest(match, message.payload);
    }
  }

  void _onView(Map<String, Object?> payload) {
    final view = decodeLandView(payload);
    if (view == null) return;
    _view = view;
    _waiting = false;
    notifyListeners();
    _showLoopIfAsked(view);
  }

  void _onRequest(LandMatch match, Map<String, Object?> payload) {
    final request = decodeLandRequest(payload);
    if (request is ActionRequest &&
        match.apply(LandSeat.guest, request.action, step: request.step)) {
      _publish();
      return;
    }
    _resync ??= Timer(resyncDelay, () => unawaited(_answer()));
  }

  /// Answer the guest's questions once the last view is on its way, so that
  /// views cannot pile up on a slow link.
  Future<void> _answer() async {
    await _lastView;
    // Null means a newer view has gone out meanwhile, or the game was closed.
    if (_resync != null) _publish();
  }

  /// Host only: show this player their view and send the guest theirs.
  void _publish() {
    final match = _match!;
    _resync?.cancel();
    _resync = null;
    final view = _view = match.viewFor(LandSeat.host);
    notifyListeners();
    _lastView = _send(
      MessageType.state,
      encodeLandView(match.viewFor(LandSeat.guest)),
    );
    _showLoopIfAsked(view);
  }

  /// Hand over the locked-in loop when both players are locked in. Each lock-in
  /// is good for one hand-over, however often the host asks.
  void _showLoopIfAsked(LandView view) {
    if (view.phase != LandPhase.opening || !_owesLoop) return;
    _owesLoop = false;
    _act(ShowLoop(_lockedLoop));
  }

  Future<void> _send(MessageType type, Map<String, Object?> payload) async {
    try {
      await _session.transport.send(type, payload);
    } on Object {
      // Nothing is sent twice, so a lost message would leave both players
      // waiting. End the session, and the connection overlay says so.
      await _session.transport.disconnect();
    }
  }

  @override
  void dispose() {
    _resync?.cancel();
    _resync = null;
    unawaited(_incoming.cancel());
    super.dispose();
  }
}
