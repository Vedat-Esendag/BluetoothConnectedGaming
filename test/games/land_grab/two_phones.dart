import 'package:bluetooth_connected_gaming/core/peer_transport.dart';

/// The two ends of one match: Vedat hosts and Sam is the guest.
class TwoPhones {
  TwoPhones(PeerTransport hostEnd, PeerTransport guestEnd)
    : host = _session(hostEnd, PeerRole.host, 'Vedat', 'Sam'),
      guest = _session(guestEnd, PeerRole.client, 'Sam', 'Vedat');

  final GameSession host;
  final GameSession guest;

  static GameSession _session(
    PeerTransport transport,
    PeerRole role,
    String name,
    String friend,
  ) => GameSession(
    transport: transport,
    role: role,
    localPlayerId: transport.localPeerId,
    localPlayerName: name,
    remotePlayerName: friend,
  );
}
