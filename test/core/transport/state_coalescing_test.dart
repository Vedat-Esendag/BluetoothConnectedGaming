import 'dart:async';
import 'dart:typed_data';

import 'package:bluetooth_connected_gaming/core/peer_message.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection_transport.dart';
import 'package:flutter_test/flutter_test.dart';

/// A link on which each write waits until the test lets it through.
class _SlowLink implements PeerConnection {
  final List<PeerMessage> written = <PeerMessage>[];
  Completer<void> _gate = Completer<void>();

  void letOneThrough() {
    final gate = _gate;
    _gate = Completer<void>();
    gate.complete();
  }

  @override
  Future<void> send(Uint8List chunk) {
    // One chunk per frame here, so what follows the length prefix is a frame.
    written.add(PeerMessage.fromWire(Uint8List.sublistView(chunk, 4)));
    return _gate.future;
  }

  @override
  int get maxChunkBytes => 512;

  @override
  String get peerId => 'peer';

  @override
  PeerConnectionState get state => PeerConnectionState.connected;

  @override
  Stream<PeerConnectionState> get stateChanges => const Stream.empty();

  @override
  Stream<Uint8List> get incomingBytes => const Stream.empty();

  @override
  Future<void> close() async {}
}

void main() {
  late _SlowLink link;
  late PeerConnectionTransport transport;

  setUp(() {
    link = _SlowLink();
    transport = PeerConnectionTransport(
      connection: link,
      localPeerId: 'host-1',
    );
  });

  void sendState(int n) => unawaited(
    transport.send(MessageType.state, <String, Object?>{'n': n}),
  );

  Future<void> drain() async {
    for (var i = 0; i < 10; i++) {
      await pumpEventQueue();
      link.letOneThrough();
    }
  }

  test('a slow link carries the newest state, not a backlog', () async {
    sendState(0);
    await pumpEventQueue();
    for (var n = 1; n <= 50; n++) {
      sendState(n);
    }
    await drain();

    expect(link.written.map((m) => m.payload['n']), <int>[0, 50]);
    expect(link.written.map((m) => m.seq), <int>[0, 1]);
  });

  test('state never overtakes a message sent before it', () async {
    sendState(0);
    await pumpEventQueue();
    sendState(1);
    unawaited(transport.send(MessageType.input, const <String, Object?>{}));
    sendState(2);
    await drain();

    expect(link.written.map((m) => m.type), <String>[
      'state',
      'state',
      'input',
      'state',
    ]);
    expect(link.written.last.payload['n'], 2);
  });
}
