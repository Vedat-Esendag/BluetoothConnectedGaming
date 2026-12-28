import 'dart:typed_data';

import 'package:bluetooth_connected_gaming/core/peer_message.dart';
import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/core/session/handshake.dart';
import 'package:bluetooth_connected_gaming/core/transport/frame_codec.dart';

/// The bytes a peer playing [role] sends to introduce itself.
Uint8List handshakeBytes(PeerRole role) => chunkFrame(
  PeerMessage(
    type: MessageType.handshake.wire,
    senderId: '${role.name}-peer',
    seq: 0,
    payload: <String, Object?>{
      HandshakeKeys.name: 'Sam',
      HandshakeKeys.role: role.name,
      HandshakeKeys.game: 'pool',
    },
  ).toWire(),
  maxChunkBytes: 512,
).single;
