import 'dart:async';

import 'package:bluetooth_connected_gaming/core/peer_message.dart';
import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_action.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_match.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_view.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/net/cup_codec.dart';
import 'package:flutter/foundation.dart';

/// Plays one side of a match over a [GameSession].
///
/// The host runs the [CupMatch] and sends the guest the guest's own view. The
/// guest only shows views and sends requests. The screen uses [view] and [act]
/// the same way on both phones.
class CupController extends ChangeNotifier {
  /// [match] replaces the host's match, so a test can fix the dice.
  CupController(this._session, {CupMatch? match})
    : _match = _session.isHost ? match ?? CupMatch() : null {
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
        _send(MessageType.input, encodeCupRequest(const SyncRequest())),
      );
    }
  }

  /// How long the host gathers questions before answering with one view, so a
  /// flood of requests cannot become a flood of frames.
  static const Duration resyncDelay = Duration(milliseconds: 100);

  final GameSession _session;
  final CupMatch? _match;
  late final StreamSubscription<PeerMessage> _incoming;
  Timer? _resync;
  CupView? _view;
  bool _waiting = false;

  /// What this player may see, or null until the host has sent it.
  CupView? get view => _view;

  /// Whether the guest's last action is still unanswered.
  bool get isWaiting => _waiting;

  /// Do [action] as this device's player. Ignored if it is not allowed.
  void act(CupAction action) {
    final view = _view;
    if (view == null || _waiting) return;
    final match = _match;
    if (match != null) {
      if (match.apply(CupSeat.host, action, step: view.step)) _publish();
      return;
    }
    // The host always answers, with the old view if it refuses.
    _waiting = true;
    notifyListeners();
    unawaited(
      _send(
        MessageType.input,
        encodeCupRequest(ActionRequest(action, step: view.step)),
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
    final view = decodeCupView(payload);
    if (view == null) return;
    _view = view;
    _waiting = false;
    notifyListeners();
  }

  void _onRequest(CupMatch match, Map<String, Object?> payload) {
    final request = decodeCupRequest(payload);
    if (request is ActionRequest &&
        match.apply(CupSeat.guest, request.action, step: request.step)) {
      _publish();
      return;
    }
    _resync ??= Timer(resyncDelay, _publish);
  }

  /// Host only: show this player their view and send the guest theirs.
  void _publish() {
    final match = _match!;
    _resync?.cancel();
    _resync = null;
    _view = match.viewFor(CupSeat.host);
    notifyListeners();
    unawaited(
      _send(MessageType.state, encodeCupView(match.viewFor(CupSeat.guest))),
    );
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
    unawaited(_incoming.cancel());
    super.dispose();
  }
}
