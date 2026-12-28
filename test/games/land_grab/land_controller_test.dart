import 'dart:math';

import 'package:bluetooth_connected_gaming/core/peer_message.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_action.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_controller.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_match.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_seat.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_view.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/net/land_codec.dart';
import 'package:flutter_test/flutter_test.dart';

import 'direct_transport.dart';
import 'loops.dart';
import 'two_phones.dart';

void main() {
  late DirectTransport hostEnd;
  late DirectTransport guestEnd;
  late LandController host;
  late LandController guest;

  setUp(() async {
    (hostEnd, guestEnd) = DirectTransport.pair();
    final phones = TwoPhones(hostEnd, guestEnd);
    host = LandController(
      phones.host,
      match: LandMatch(random: Random(1)),
    );
    guest = LandController(phones.guest);
    addTearDown(host.dispose);
    addTearDown(guest.dispose);
    await Future<void>.delayed(LandController.resyncDelay * 2);
  });

  Future<void> settle() => pumpEventQueue();

  Future<void> start() async {
    host.ready();
    guest.ready();
    await settle();
    expect(guest.view!.phase, LandPhase.drawing);
  }

  /// The keys of every payload that has crossed the link, either way.
  Set<String> keysSent() => <String>{
    for (final message in <PeerMessage>[...hostEnd.sent, ...guestEnd.sent])
      ...message.payload.keys,
  };

  test('both see the same map', () async {
    await start();
    List<Point<int>> spots(LandController phone) => <Point<int>>[
      for (final treasure in phone.view!.map!.treasures) treasure.at,
    ];
    expect(spots(guest), spots(host));
  });

  for (final hostFirst in <bool>[true, false]) {
    final first = hostFirst ? 'host' : 'guest';
    test('no drawing crosses the link until both lock in, $first '
        'first', () async {
      await start();
      void lockIn({required bool isHost}) =>
          isHost ? host.lockIn(everything) : guest.lockIn(almostEverything);

      lockIn(isHost: hostFirst);
      await settle();
      expect(keysSent().intersection(<String>{'a', 'b', 'l'}), isEmpty);
      expect((hostFirst ? guest : host).view!.friendIsDone, isTrue);

      final hostSentBefore = hostEnd.sent.length;
      lockIn(isHost: !hostFirst);
      await settle();
      for (final phone in <LandController>[host, guest]) {
        expect(phone.view!.phase, LandPhase.reveal);
        expect(phone.view!.hostLoop!.points, everything.points);
        expect(phone.view!.guestLoop!.points, almostEverything.points);
        expect(phone.view!.guestCoins, 13);
      }
      // The guest hands its loop over before it is shown the host's.
      final withLoops = hostEnd.sent
          .skip(hostSentBefore)
          .where((m) => m.payload.containsKey('a'));
      expect(withLoops, hasLength(1));
      expect(withLoops.single.payload, contains('b'));
    });
  }

  test('running out of time with nothing drawn still ends the round', () async {
    await start();
    host.lockIn(null);
    guest.lockIn(almostEverything);
    await settle();
    expect(host.view!.phase, LandPhase.reveal);
    expect(host.view!.hostLoop, isNull);
    expect(host.view!.coinsOf(LandSeat.guest), 13);
  });

  test('locking in twice keeps the first loop', () async {
    await start();
    host
      ..lockIn(everything)
      ..lockIn(almostEverything);
    guest
      ..lockIn(almostEverything)
      ..lockIn(everything);
    await settle();
    expect(host.view!.hostLoop!.points, everything.points);
    expect(host.view!.guestLoop!.points, almostEverything.points);
  });

  test('a flood of bad requests is answered once', () async {
    await start();
    final before = hostEnd.sent.length;
    for (var i = 0; i < 50; i++) {
      await guestEnd.send(MessageType.input, const <String, Object?>{'k': 1});
    }
    await Future<void>.delayed(LandController.resyncDelay * 2);
    expect(hostEnd.sent.length, before + 1);
    expect(host.view!.phase, LandPhase.drawing);
  });

  test(
    'an old request is refused and answered with the current view',
    () async {
      await start();
      final before = hostEnd.sent.length;
      await guestEnd.send(
        MessageType.input,
        encodeLandRequest(const ActionRequest(LockIn(), step: 0)),
      );
      await Future<void>.delayed(LandController.resyncDelay * 2);
      expect(host.view!.friendIsDone, isFalse);
      expect(hostEnd.sent.length, before + 1);
      expect(hostEnd.sent.last.payload['s'], host.view!.step);
    },
  );

  test('the guest hands over one loop per lock-in, however often it is '
      'asked', () async {
    await start();
    Future<int> askForLoop(int step) async {
      final payload = <String, Object?>{
        ...hostEnd.sent.last.payload,
        's': step,
        'p': LandPhase.opening.index,
      };
      await hostEnd.send(MessageType.state, payload);
      await settle();
      return guestEnd.sent.where((m) => m.payload['k'] == 'show').length;
    }

    expect(await askForLoop(5), 0, reason: 'nothing is locked in');
    await hostEnd.send(
      MessageType.state,
      encodeLandView(
        (LandMatch(random: Random(1))
              ..apply(LandSeat.host, const Ready(), step: 0)
              ..apply(LandSeat.guest, const Ready(), step: 0))
            .viewFor(LandSeat.guest),
      ),
    );
    await settle();
    guest.lockIn(everything);
    await settle();
    expect(await askForLoop(6), 1);
    expect(await askForLoop(7), 1);
    expect(await askForLoop(8), 1);
  });

  test('the guest ignores a view that cannot be', () async {
    await start();
    await hostEnd.send(MessageType.state, const <String, Object?>{'p': 9});
    await settle();
    expect(guest.view!.phase, LandPhase.drawing);
  });

  test('a message that cannot be sent ends the session', () async {
    await start();
    guestEnd.failsToSend = true;
    guest.lockIn(everything);
    await settle();
    expect(guestEnd.state, PeerConnectionState.disconnected);
  });
}
