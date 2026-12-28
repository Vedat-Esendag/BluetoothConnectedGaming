// The plugin's iOS classes are only reachable through src/ from a Linux test.
// ignore_for_file: depend_on_referenced_packages

import 'dart:typed_data';

import 'package:bluetooth_connected_gaming/core/peer_message.dart';
import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/ble_scanner.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/bluetooth_low_energy_host.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/bluetooth_low_energy_scanner.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/gatt_contract.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection.dart';
import 'package:bluetooth_connected_gaming/shell/lobby/lobby_controller.dart';
import 'package:bluetooth_low_energy_darwin/src/api.g.dart';
import 'package:bluetooth_low_energy_darwin/src/central_manager_impl.dart';
import 'package:bluetooth_low_energy_darwin/src/peripheral_manager_impl.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/peer_frames.dart';
import '../../../support/plugin_native_side.dart';

const String _peerId = '11111111-2222-3333-4444-555555555555';
const String _strangerId = '99999999-2222-3333-4444-555555555555';

/// Runs the real adapters and lobby against the plugin's real iOS classes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CentralManagerImpl central;
  late PeripheralManagerImpl peripheral;
  late LobbyController lobby;

  /// The service CoreBluetooth currently publishes.
  MutableGATTServiceArgs? published;
  final notified = <String>[];

  Future<void> start({
    BluetoothLowEnergyStateArgs state = BluetoothLowEnergyStateArgs.poweredOn,
  }) async {
    published = null;
    notified.clear();
    PluginNativeSide(
        'bluetooth_low_energy_darwin',
        CentralManagerHostApi.pigeonChannelCodec,
      )
      ..handle('CentralManagerHostApi', <String, NativeCall>{
        'initialize': (_) => null,
        'getState': (_) => state,
        'startDiscovery': (_) => null,
        'stopDiscovery': (_) => null,
        'connect': (_) => null,
        'disconnect': (_) => null,
        'getMaximumWriteLength': (_) => 512,
        'discoverServices': (_) => <GATTServiceArgs>[
          GATTServiceArgs(
            hashCodeArgs: 1,
            uuidArgs: GattContract.serviceUuid,
            isPrimaryArgs: true,
            includedServicesArgs: <GATTServiceArgs>[],
            characteristicsArgs: <GATTCharacteristicArgs>[],
          ),
        ],
        'discoverIncludedServices': (_) => <GATTServiceArgs>[],
        'discoverCharacteristics': (_) => <GATTCharacteristicArgs>[
          _characteristic(2, GattContract.stateCharacteristicUuid),
          _characteristic(3, GattContract.inputCharacteristicUuid),
        ],
        'discoverDescriptors': (_) => <GATTDescriptorArgs>[],
        'setCharacteristicNotifyState': (_) {
          // The host may speak the instant notifications are on.
          central.onCharacteristicNotified(
            PeripheralArgs(uuidArgs: _peerId),
            _characteristic(2, GattContract.stateCharacteristicUuid),
            handshakeBytes(PeerRole.host),
          );
          return null;
        },
        'writeCharacteristic': (_) => null,
      })
      ..handle('PeripheralManagerHostApi', <String, NativeCall>{
        'initialize': (_) => null,
        'getState': (_) => state,
        'addService': (args) {
          published = args.first! as MutableGATTServiceArgs;
          return null;
        },
        'removeAllServices': (_) {
          published = null;
          return null;
        },
        'startAdvertising': (_) => null,
        'stopAdvertising': (_) => null,
        'getMaximumNotifyLength': (_) => 182,
        'respond': (_) => null,
        'updateValue': (args) {
          if (published == null) throw StateError('service was removed');
          notified.addAll((args[2]! as List<Object?>).cast<String>());
          return true;
        },
      });
    central = CentralManagerImpl();
    peripheral = PeripheralManagerImpl();
    await pumpEventQueue();
    lobby = LobbyController(
      host: BluetoothLowEnergyHost(manager: peripheral),
      scanner: BluetoothLowEnergyScanner(manager: central),
      gameId: 'pool',
    );
    addTearDown(lobby.dispose);
  }

  void subscribe(String centralId, {bool on = true}) =>
      peripheral.onCharacteristicNotifyStateChanged(
        CentralArgs(uuidArgs: centralId),
        published!.characteristicsArgs.first.hashCodeArgs,
        on,
      );

  void write(String centralId, Uint8List bytes) =>
      peripheral.didReceiveWrite(<ATTRequestArgs>[
        ATTRequestArgs(
          hashCodeArgs: 7,
          centralArgs: CentralArgs(uuidArgs: centralId),
          characteristicHashCodeArgs:
              published!.characteristicsArgs.last.hashCodeArgs,
          valueArgs: bytes,
          offsetArgs: 0,
        ),
      ]);

  Future<GameSession> hostAMatch() async {
    await lobby.startHosting('Vedat');
    expect(lobby.state, isA<LobbyHosting>());
    subscribe(_peerId);
    // Same turn: long before the lobby has built a transport.
    write(_peerId, handshakeBytes(PeerRole.client));
    await pumpEventQueue();
    expect(lobby.state, isA<LobbyReady>());
    return (lobby.state as LobbyReady).session;
  }

  test('an iPhone hosts a match and can send state in it', () async {
    await start();
    final session = await hostAMatch();
    expect(session.remotePlayerName, 'Sam');

    notified.clear();
    await session.transport.send(MessageType.state, <String, Object?>{'n': 1});
    expect(notified, <String>[_peerId]);
  });

  test('an iPhone host refuses a second joiner once a match is on', () async {
    await start();
    final session = await hostAMatch();

    subscribe(_strangerId);
    await pumpEventQueue();
    notified.clear();
    await session.transport.send(MessageType.state, <String, Object?>{'n': 1});
    expect(notified, <String>[_peerId]);

    // Nor does the seat reopen when the first joiner leaves.
    subscribe(_peerId, on: false);
    await pumpEventQueue();
    expect(session.transport.state, PeerConnectionState.disconnected);
    subscribe(_strangerId);
    await pumpEventQueue();
    expect((lobby.state as LobbyReady).session, same(session));
  });

  test('an iPhone joins a match it discovered', () async {
    await start();
    await lobby.startScanning();
    await pumpEventQueue();
    central.onDiscovered(
      PeripheralArgs(uuidArgs: _peerId),
      -40,
      AdvertisementArgs(
        nameArgs: 'Sam',
        serviceUUIDsArgs: <String>[GattContract.serviceUuid],
        serviceDataArgs: <String, Uint8List>{},
      ),
    );
    await pumpEventQueue();
    final found = (lobby.state as LobbyScanning).hosts.single;

    await lobby.join(found, 'Vedat');

    expect(lobby.state, isA<LobbyReady>());
    expect((lobby.state as LobbyReady).session.remotePlayerName, 'Sam');
  });

  test('joining a host that was never discovered fails cleanly', () async {
    await start();
    await expectLater(
      BluetoothLowEnergyScanner(manager: central).connect(_peerId),
      throwsA(
        isA<BleException>().having(
          (e) => e.reason,
          'reason',
          JoinFailureReason.connectionRefused,
        ),
      ),
    );
  });

  test('denied permission is reported, not thrown', () async {
    await start(state: BluetoothLowEnergyStateArgs.unauthorized);
    await lobby.startHosting('Vedat');
    expect((lobby.state as LobbyFailed).message, contains('permission'));
    await lobby.startScanning();
    expect((lobby.state as LobbyFailed).message, contains('permission'));
  });
}

GATTCharacteristicArgs _characteristic(int hashCode, String uuid) =>
    GATTCharacteristicArgs(
      hashCodeArgs: hashCode,
      uuidArgs: uuid,
      propertyNumbersArgs: <int>[],
      descriptorsArgs: <GATTDescriptorArgs>[],
    );
