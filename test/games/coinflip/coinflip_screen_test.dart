import 'dart:async';

import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection_transport.dart';
import 'package:bluetooth_connected_gaming/games/coinflip/coinflip_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/loopback_peer_connection.dart';

void main() {
  testWidgets('two phones play round after round, and names always fit', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(750, 667)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (hostLink, guestLink) = LoopbackPeerConnection.pair();
    const longName = 'WWWWWWWWWWWWWWWWWWWWWWWW';
    final transports = <PeerConnectionTransport>[];
    CoinFlipScreen screen(LoopbackPeerConnection link, PeerRole role) {
      final transport = PeerConnectionTransport(
        connection: link,
        localPeerId: role.name,
      );
      transports.add(transport);
      return CoinFlipScreen(
        session: GameSession(
          transport: transport,
          role: role,
          localPlayerId: role.name,
          localPlayerName: longName,
          remotePlayerName: longName,
        ),
      );
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: <Widget>[
            Expanded(child: screen(hostLink, PeerRole.host)),
            Expanded(child: screen(guestLink, PeerRole.client)),
          ],
        ),
      ),
    );

    for (var round = 1; round <= 2; round++) {
      await tester.tap(find.text('Heads'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Flip the coin'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.text('$round flips'),
        findsNothing,
        reason: 'the score waits for the coin to land',
      );
      await tester.pumpAndSettle();
      expect(find.text('$round flips'), findsNWidgets(2));
    }

    for (final transport in transports) {
      unawaited(transport.disconnect());
    }
    await tester.pump(const Duration(seconds: 5));
  });
}
