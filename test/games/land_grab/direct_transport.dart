import 'dart:async';

import 'package:bluetooth_connected_gaming/core/peer_message.dart';
import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection.dart';

/// A [PeerTransport] that hands each message straight to its partner, encoded
/// and parsed as on a real link.
///
/// Widget tests use it because it owns no timers, which a widget test does not
/// allow to outlive it. It can also be told to fail, as a radio does.
class DirectTransport implements PeerTransport {
  DirectTransport._(this.localPeerId);

  static (DirectTransport, DirectTransport) pair() {
    final host = DirectTransport._('host-1');
    final guest = DirectTransport._('client-1');
    host._partner = guest;
    guest._partner = host;
    return (host, guest);
  }

  @override
  final String localPeerId;

  /// Every message this end has sent.
  final List<PeerMessage> sent = <PeerMessage>[];

  /// Makes every send fail while the link still looks fine.
  bool failsToSend = false;

  late final DirectTransport _partner;
  final StreamController<PeerMessage> _incoming =
      StreamController<PeerMessage>.broadcast();
  final StreamController<PeerConnectionState> _states =
      StreamController<PeerConnectionState>.broadcast();
  PeerConnectionState _state = PeerConnectionState.connected;
  int _seq = 0;

  @override
  Stream<PeerMessage> get incoming => _incoming.stream;

  @override
  Stream<PeerConnectionState> get connectionState => _states.stream;

  @override
  PeerConnectionState get state => _state;

  @override
  Future<void> send(MessageType type, Map<String, Object?> payload) async {
    if (failsToSend) throw StateError('write failed');
    final message = PeerMessage(
      type: type.wire,
      senderId: localPeerId,
      seq: _seq++,
      payload: payload,
    );
    sent.add(message);
    _partner._incoming.add(PeerMessage.fromWire(message.toWire()));
  }

  @override
  Future<void> disconnect() async {
    for (final end in <DirectTransport>[this, _partner]) {
      if (end._state == PeerConnectionState.disconnected) continue;
      end._state = PeerConnectionState.disconnected;
      end._states.add(end._state);
    }
  }
}
