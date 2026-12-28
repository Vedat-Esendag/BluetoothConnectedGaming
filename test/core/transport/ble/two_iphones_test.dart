import 'dart:async';

import 'package:bluetooth_connected_gaming/core/peer_message.dart';
import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/core/session/screen_awake.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/bluetooth_low_energy_host.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/bluetooth_low_energy_scanner.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection.dart';
import 'package:bluetooth_connected_gaming/shell/lobby/lobby_controller.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_iphone_pair.dart';

/// The whole path a match takes, on both phones at once: lobby, real radio
/// adapters, transport and handshake, over a stack with iOS's limitations.
void main() {
  late FakeAsync clock;
  late FakeIPhonePair phones;
  late LobbyController hosting;
  late LobbyController joining;
  late _RecordingScreen hostScreen;
  late _RecordingScreen joinerScreen;

  void setUpPhones({String joinerPicks = 'pool'}) {
    clock = FakeAsync();
    phones = FakeIPhonePair();
    hostScreen = _RecordingScreen();
    joinerScreen = _RecordingScreen();
    hosting = LobbyController(
      host: BluetoothLowEnergyHost(manager: phones.host),
      scanner: BluetoothLowEnergyScanner(manager: phones.joiner),
      gameId: 'pool',
      screenAwake: hostScreen,
    );
    joining = LobbyController(
      host: BluetoothLowEnergyHost(manager: phones.host),
      scanner: BluetoothLowEnergyScanner(manager: phones.joiner),
      gameId: joinerPicks,
      screenAwake: joinerScreen,
    );
  }

  /// Start [work] on the phones' clock.
  void tap(Future<void> Function() work) => clock.run((_) => unawaited(work()));

  /// Let [duration] pass on the phones' clock.
  ///
  /// In steps, handing control back in between: cancelling a subscription
  /// completes on the real event loop, which a fake clock alone never runs.
  Future<void> elapse(Duration duration) async {
    const step = Duration(milliseconds: 50);
    for (var passed = Duration.zero; passed < duration; passed += step) {
      clock.elapse(step);
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Host on one phone, find it on the other, and tap it.
  Future<void> tapThrough() async {
    tap(() => hosting.startHosting('Ada'));
    await elapse(const Duration(milliseconds: 100));
    tap(() => joining.startScanning());
    await elapse(const Duration(milliseconds: 100));
    final found = (joining.state as LobbyScanning).hosts.single;
    expect(found.name, 'Ada', reason: 'the late name must replace the blank');
    tap(() => joining.join(found, 'Grace'));
    await elapse(const Duration(seconds: 1));
  }

  GameSession sessionOf(LobbyController lobby) =>
      (lobby.state as LobbyReady).session;

  Future<void> tearDownPhones() async {
    clock.run((_) {
      hosting.dispose();
      joining.dispose();
    });
    await elapse(const Duration(seconds: 5));
    expect(clock.pendingTimers, isEmpty, reason: 'nothing may outlive a lobby');
  }

  test('two iPhones find each other, connect, and play both ways', () async {
    setUpPhones();
    await tapThrough();
    expect(sessionOf(hosting).remotePlayerName, 'Grace');
    expect(sessionOf(joining).remotePlayerName, 'Ada');

    final atJoiner = <PeerMessage>[];
    final atHost = <PeerMessage>[];
    sessionOf(joining).transport.incoming.listen(atJoiner.add);
    sessionOf(hosting).transport.incoming.listen(atHost.add);
    final table = <String, Object?>{'balls': List<int>.filled(150, 7)};
    tap(() => sessionOf(hosting).transport.send(MessageType.state, table));
    tap(
      () => sessionOf(
        joining,
      ).transport.send(MessageType.input, <String, Object?>{'power': 3}),
    );

    // Long enough for many heartbeats: they must keep the match alive
    // without ever showing up as messages.
    await elapse(const Duration(minutes: 5));
    expect(atJoiner.single.payload, table);
    expect(atHost.single.payload, <String, Object?>{'power': 3});
    expect(
      sessionOf(hosting).transport.state,
      PeerConnectionState.connected,
    );
    expect(
      sessionOf(joining).transport.state,
      PeerConnectionState.connected,
    );
    await tearDownPhones();
  });

  for (final leaver in PeerRole.values) {
    test('when the ${leaver.name} leaves, the other is told at once', () async {
      setUpPhones();
      await tapThrough();
      final (leaving, staying) = leaver == PeerRole.host
          ? (hosting, joining)
          : (joining, hosting);

      tap(() => sessionOf(leaving).transport.disconnect());
      await elapse(const Duration(milliseconds: 100));

      expect(
        sessionOf(staying).transport.state,
        PeerConnectionState.disconnected,
      );
      await tearDownPhones();
    });
  }

  test('an app that is killed is noticed by both sides within 12 s', () async {
    setUpPhones();
    await tapThrough();
    final states = <PeerConnectionState>[];
    sessionOf(hosting).transport.connectionState.listen(states.add);

    phones.inRange = false;
    await elapse(const Duration(seconds: 5));
    expect(states, isEmpty, reason: 'a short stall is not a lost player');
    await elapse(const Duration(seconds: 7));

    expect(states, <PeerConnectionState>[PeerConnectionState.disconnected]);
    expect(
      sessionOf(joining).transport.state,
      PeerConnectionState.disconnected,
    );
    await tearDownPhones();
  });

  test('joining a host that has gone fails instead of hanging', () async {
    setUpPhones();
    tap(() => hosting.startHosting('Ada'));
    await elapse(const Duration(milliseconds: 100));
    tap(() => joining.startScanning());
    await elapse(const Duration(milliseconds: 100));
    final found = (joining.state as LobbyScanning).hosts.single;

    phones.inRange = false;
    tap(() => joining.join(found, 'Grace'));
    await elapse(const Duration(seconds: 13));

    expect(joining.state, isA<LobbyFailed>());
    expect(phones.joiner.disconnects, 1, reason: 'or it could connect later');
    expect(joinerScreen.calls.last, isFalse);
    await tearDownPhones();
  });

  test('players who picked different games are told, not connected', () async {
    setUpPhones(joinerPicks: 'coinflip');
    await tapThrough();
    expect(
      (joining.state as LobbyFailed).message,
      contains('different game'),
    );
    // The host keeps waiting for the friend who picks the right one.
    expect(hosting.state, isA<LobbyHosting>());
    expect(phones.host.advertisement?.name, 'Ada');
    await tearDownPhones();
  });

  test('hosting again right after cancelling ends up on air', () async {
    setUpPhones();
    phones.host.startDelay = const Duration(milliseconds: 300);
    tap(() => hosting.startHosting('Ada'));
    await elapse(const Duration(milliseconds: 100));
    tap(() => hosting.cancel());
    tap(() => hosting.startHosting('Ada again'));
    await elapse(const Duration(seconds: 1));

    expect(hosting.state, isA<LobbyHosting>());
    expect(phones.host.advertisement?.name, 'Ada again');

    tap(() => hosting.cancel());
    await elapse(const Duration(seconds: 1));
    expect(phones.host.advertisement, isNull);
    await tearDownPhones();
  });

  test('cancelling while the radio starts leaves nothing on air', () async {
    setUpPhones();
    phones.host.startDelay = const Duration(milliseconds: 300);
    tap(() => hosting.startHosting('Ada'));
    await elapse(const Duration(milliseconds: 100));
    tap(() => hosting.cancel());
    await elapse(const Duration(seconds: 1));

    expect(hosting.state, isA<LobbyIdle>());
    expect(phones.host.advertisement, isNull);
    await tearDownPhones();
  });

  test('a join given up on never disturbs the next one', () async {
    setUpPhones();
    tap(() => hosting.startHosting('Ada'));
    await elapse(const Duration(milliseconds: 100));
    tap(() => joining.startScanning());
    await elapse(const Duration(milliseconds: 100));
    final found = (joining.state as LobbyScanning).hosts.single;
    phones.inRange = false;
    tap(() => joining.join(found, 'Grace'));
    await elapse(const Duration(seconds: 1));
    tap(() => joining.cancel());
    await elapse(const Duration(seconds: 3));
    expect(phones.joiner.disconnects, 1, reason: 'the pending dial is dropped');

    phones.inRange = true;
    tap(() => joining.join(found, 'Grace'));
    // Past the moment the first attempt runs out of time.
    await elapse(const Duration(seconds: 15));

    expect(
      sessionOf(joining).transport.state,
      PeerConnectionState.connected,
    );
    expect(phones.joiner.disconnects, 1);
    await tearDownPhones();
  });

  test('the same phones can play again after a match', () async {
    setUpPhones();
    await tapThrough();
    tap(() => sessionOf(joining).transport.disconnect());
    await elapse(const Duration(seconds: 1));
    tap(() => hosting.cancel());
    tap(() => joining.cancel());
    await elapse(const Duration(seconds: 1));

    await tapThrough();

    expect(sessionOf(hosting).remotePlayerName, 'Grace');
    await tearDownPhones();
  });

  test('the screen stays on from hosting until the lobby closes', () async {
    setUpPhones();
    expect(hostScreen.calls, isEmpty);
    await tapThrough();
    expect(hostScreen.calls, <bool>[true]);
    await tearDownPhones();
    expect(hostScreen.calls, <bool>[true, false]);
  });
}

class _RecordingScreen implements ScreenAwake {
  final List<bool> calls = <bool>[];

  @override
  Future<void> hold({required bool on}) async => calls.add(on);
}
