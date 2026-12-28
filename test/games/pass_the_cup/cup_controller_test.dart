import 'dart:async';

import 'package:bluetooth_connected_gaming/core/peer_message.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection_transport.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_action.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_controller.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_hand.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_view.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/loopback_peer_connection.dart';
import 'direct_transport.dart';
import 'fixed_dice.dart';
import 'two_phones.dart';

const List<int> _threeFives = <int>[5, 5, 5, 1, 2];
const Claim _claimThreeFives = Claim(CupHand(CupRank.three, 5));
const Claim _claimFourFives = Claim(CupHand(CupRank.four, 5));

void main() {
  late TwoPhones phones;
  late List<PeerMessage> toGuest;
  late CupController host;
  late CupController guest;

  /// Lets messages land, and any batched answer go out.
  Future<void> settle() async {
    await pumpEventQueue();
    await Future<void>.delayed(CupController.resyncDelay * 1.5);
    await pumpEventQueue();
  }

  Future<void> open(List<int> rolls, {CupSeat opener = CupSeat.host}) async {
    host = CupController(phones.host, match: matchWith(rolls, opener: opener));
    guest = CupController(phones.guest);
    addTearDown(host.dispose);
    addTearDown(guest.dispose);
    await settle();
  }

  setUp(() {
    // The real framing and validation, at the smallest Bluetooth packet size.
    final (hostLink, guestLink) = LoopbackPeerConnection.pair();
    phones = TwoPhones(
      PeerConnectionTransport(connection: hostLink, localPeerId: 'host-1'),
      PeerConnectionTransport(connection: guestLink, localPeerId: 'client-1'),
    );
    toGuest = <PeerMessage>[];
    phones.guest.transport.incoming.listen(toGuest.add);
    addTearDown(phones.host.transport.disconnect);
    addTearDown(phones.guest.transport.disconnect);
  });

  test('a round plays out across both phones', () async {
    await open(<int>[..._threeFives, 1, 1, 1, 2, 3]);
    expect(host.view!.dice, _threeFives);
    expect(guest.view!.dice, isNull);

    host.act(_claimThreeFives);
    await settle();
    expect(guest.view!.claim, _claimThreeFives.hand);

    guest.act(const Believe());
    expect(guest.isWaiting, isTrue);
    await settle();
    expect(guest.isWaiting, isFalse);
    expect(guest.view!.dice, _threeFives);
    expect(host.view!.dice, isNull);

    guest.act(_claimFourFives);
    await settle();
    host.act(const CallLiar());
    await settle();
    for (final view in <CupView>[host.view!, guest.view!]) {
      expect(view.dice, _threeFives);
      expect(view.roundLoser, CupSeat.guest);
      expect(view.guestLives, 2);
    }

    guest.act(const Ready());
    host.act(const Ready());
    await settle();
    expect(guest.view!.phase, CupPhase.holding);
    expect(guest.view!.dice, <int>[1, 1, 1, 2, 3]);
    expect(host.view!.dice, isNull);
  });

  test('hidden dice never cross the link', () async {
    await open(<int>[..._threeFives, 6]);
    host.act(const Reroll(<int>{4}));
    await settle();
    host.act(_claimThreeFives);
    await settle();

    final states = toGuest.where((m) => m.type == MessageType.state.wire);
    expect(states, isNotEmpty);
    for (final message in states) {
      expect(message.payload, isNot(contains('d')));
    }
    expect(guest.view!.rerolled, 1, reason: 'the count is no secret');
  });

  test('a guest who opens the game late still gets the match', () async {
    host = CupController(phones.host, match: matchWith(_threeFives));
    addTearDown(host.dispose);
    await settle();
    guest = CupController(phones.guest);
    addTearDown(guest.dispose);
    await settle();
    expect(guest.view, isNotNull);
  });

  test('a host who opens the game late still sends the match', () async {
    guest = CupController(phones.guest);
    addTearDown(guest.dispose);
    await settle();
    expect(guest.view, isNull);
    host = CupController(phones.host, match: matchWith(_threeFives));
    addTearDown(host.dispose);
    await settle();
    expect(guest.view, isNotNull);
  });

  test('a refused action changes nothing and frees the guest', () async {
    await open(_threeFives);
    guest.act(const CallLiar());
    expect(guest.isWaiting, isTrue);
    await settle();
    expect(guest.isWaiting, isFalse);
    expect(guest.view!.phase, CupPhase.holding);
    expect(host.view!.phase, CupPhase.holding);
  });

  test('a flood of bad requests gets one answer', () async {
    await open(_threeFives);
    toGuest.clear();
    for (var i = 0; i < 50; i++) {
      unawaited(
        phones.guest.transport.send(MessageType.input, <String, Object?>{
          'k': 'peek',
        }),
      );
    }
    await settle();
    expect(toGuest, hasLength(1));
  });

  test('the guest ignores a view that cannot be right', () async {
    await open(_threeFives);
    final before = guest.view;
    await phones.host.transport.send(MessageType.state, <String, Object?>{
      's': 99,
    });
    await settle();
    expect(guest.view, same(before));
  });

  for (final sender in CupSeat.values) {
    test('a lost message from the ${sender.name} ends the session', () async {
      final (hostEnd, guestEnd) = DirectTransport.pair();
      phones = TwoPhones(hostEnd, guestEnd);
      await open(_threeFives, opener: sender);

      final isHost = sender == CupSeat.host;
      (isHost ? hostEnd : guestEnd).failsToSend = true;
      (isHost ? host : guest).act(_claimThreeFives);
      await settle();

      expect(hostEnd.state, PeerConnectionState.disconnected);
      expect(guestEnd.state, PeerConnectionState.disconnected);
    });
  }
}
