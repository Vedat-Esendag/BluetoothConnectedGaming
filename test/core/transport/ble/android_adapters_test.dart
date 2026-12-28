// The plugin's Android classes are only reachable through src/ from here.
// ignore_for_file: depend_on_referenced_packages

import 'dart:async';
import 'dart:typed_data';

import 'package:bluetooth_connected_gaming/core/peer_message.dart';
import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/ble_scanner.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/bluetooth_low_energy_host.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/bluetooth_low_energy_scanner.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/gatt_contract.dart';
import 'package:bluetooth_connected_gaming/shell/lobby/lobby_controller.dart';
import 'package:bluetooth_low_energy_android/src/api.g.dart';
import 'package:bluetooth_low_energy_android/src/central_manager_impl.dart';
import 'package:bluetooth_low_energy_android/src/peripheral_manager_impl.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';

import '../../../support/peer_frames.dart';
import '../../../support/plugin_native_side.dart';

const String _peerAddress = '7A:BB:CC:DD:EE:01';
const String _earlyStranger = '7A:BB:CC:DD:EE:02';
const String _lateStranger = '7A:BB:CC:DD:EE:03';

/// Runs the real adapters and lobby against the plugin's real Android classes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CentralManagerImpl central;
  late PeripheralManagerImpl peripheral;
  late LobbyController lobby;
  late BluetoothLowEnergyStateArgs state;

  MutableGATTServiceArgs? published;
  final connectedTo = <Object?>[];
  final notified = <Uint8List>[];

  /// Centrals the host disconnected.
  final dropped = <Object?>[];

  Future<void> start({
    BluetoothLowEnergyStateArgs initialState = BluetoothLowEnergyStateArgs.on,
  }) async {
    state = initialState;
    published = null;
    connectedTo.clear();
    notified.clear();
    dropped.clear();
    final on = Uint8List.fromList(<int>[1, 0]);
    final indicate = Uint8List.fromList(<int>[2, 0]);
    final off = Uint8List.fromList(<int>[0, 0]);
    PluginNativeSide(
        'bluetooth_low_energy_android',
        CentralManagerHostApi.pigeonChannelCodec,
      )
      ..handle('CentralManagerHostApi', <String, NativeCall>{
        'initialize': (_) => CentralManagerArgs(
          enableNotificationValue: on,
          enableIndicationValue: indicate,
          disableNotificationValue: off,
        ),
        'getState': (_) => state,
        'authorize': (_) {
          state = BluetoothLowEnergyStateArgs.on;
          // Android answers first and resumes the app just after.
          Timer(const Duration(milliseconds: 20), () {
            central.didChangeAppLifecycleState(AppLifecycleState.resumed);
          });
          return true;
        },
        'startDiscovery': (_) => null,
        'stopDiscovery': (_) => null,
        'connect': (args) {
          connectedTo.add(args.first);
          return null;
        },
        'disconnect': (_) => null,
        'requestMTU': (args) {
          central.onMTUChanged(
            PeripheralArgs(addressArgs: _peerAddress),
            args[1]! as int,
          );
          return args[1];
        },
        'discoverGATT': (_) => <GATTServiceArgs>[
          GATTServiceArgs(
            hashCodeArgs: 1,
            uuidArgs: GattContract.serviceUuid,
            isPrimaryArgs: true,
            includedServicesArgs: <GATTServiceArgs>[],
            characteristicsArgs: <GATTCharacteristicArgs>[
              _characteristic(2, GattContract.stateCharacteristicUuid),
              _characteristic(3, GattContract.inputCharacteristicUuid),
            ],
          ),
        ],
        'setCharacteristicNotification': (_) => null,
        'writeDescriptor': (_) => null,
      })
      ..handle('PeripheralManagerHostApi', <String, NativeCall>{
        'initialize': (_) => PeripheralManagerArgs(
          enableNotificationValue: on,
          enableIndicationValue: indicate,
          disableNotificationValue: off,
        ),
        'getState': (_) => state,
        'openGATTServer': (_) => null,
        'closeGATTServer': (_) => null,
        'setName': (args) => args.first,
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
        'disconnect': (args) {
          dropped.add(args.first);
          return null;
        },
        'sendResponse': (_) => null,
        'notifyCharacteristicChanged': (args) {
          if (published == null) throw StateError('service was removed');
          notified.add(args[3]! as Uint8List);
          return null;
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

  test('an Android phone hosts a match and can send state in it', () async {
    await start();
    await lobby.startHosting('Vedat');
    peripheral.onConnectionStateChanged(
      CentralArgs(addressArgs: _earlyStranger),
      0,
      ConnectionStateArgs.connected,
    );
    final joiner = CentralArgs(addressArgs: _peerAddress);
    final stateArgs = published!.characteristicsArgs.first;
    peripheral
      ..onConnectionStateChanged(joiner, 0, ConnectionStateArgs.connected)
      ..onDescriptorWriteRequest(
        joiner,
        1,
        stateArgs.descriptorsArgs.first.hashCodeArgs,
        false,
        true,
        0,
        Uint8List.fromList(<int>[1, 0]),
      )
      ..onCharacteristicWriteRequest(
        joiner,
        2,
        published!.characteristicsArgs.last.hashCodeArgs,
        false,
        true,
        0,
        handshakeBytes(PeerRole.client),
      );
    await pumpEventQueue();

    expect(lobby.state, isA<LobbyReady>());
    notified.clear();
    final session = (lobby.state as LobbyReady).session;
    await session.transport.send(MessageType.state, <String, Object?>{'n': 1});
    expect(notified, isNotEmpty);
    expect(dropped, <String>[_earlyStranger]);

    peripheral.onConnectionStateChanged(
      CentralArgs(addressArgs: _lateStranger),
      0,
      ConnectionStateArgs.connected,
    );
    await pumpEventQueue();
    expect(dropped, <String>[_earlyStranger, _lateStranger]);
  });

  test('a flood of made-up hosts is cut off', () async {
    await start();
    final found = <DiscoveredHost>[];
    final scan = BluetoothLowEnergyScanner(
      manager: central,
    ).scan(timeout: const Duration(seconds: 1)).listen(found.add);
    await pumpEventQueue();
    for (var i = 0; i < 200; i++) {
      central.onDiscovered(
        PeripheralArgs(
          addressArgs: '7A:BB:CC:DD:EE:${i.toRadixString(16).padLeft(2, '0')}',
        ),
        -40,
        AdvertisementArgs(
          nameArgs: 'Host $i',
          serviceUUIDsArgs: <String>[],
          serviceDataArgs: <String, Uint8List>{},
          manufacturerSpecificDataArgs: <ManufacturerSpecificDataArgs>[],
        ),
      );
    }
    await pumpEventQueue();
    expect(found, hasLength(50));
    await scan.cancel();
  });

  test('joining dials the discovered address with a large MTU', () async {
    await start();
    final scanner = BluetoothLowEnergyScanner(manager: central);
    final found = scanner.scan(timeout: const Duration(seconds: 1)).first;
    await pumpEventQueue();
    central.onDiscovered(
      PeripheralArgs(addressArgs: _peerAddress),
      -40,
      AdvertisementArgs(
        nameArgs: 'Sam',
        serviceUUIDsArgs: <String>[],
        serviceDataArgs: <String, Uint8List>{},
        manufacturerSpecificDataArgs: <ManufacturerSpecificDataArgs>[],
      ),
    );

    final connection = await scanner.connect((await found).id);
    addTearDown(connection.close);
    await pumpEventQueue();

    expect(connectedTo, <Object?>[_peerAddress]);
    expect(connection.maxChunkBytes, 512);
  });

  test('the first tap after granting permission works', () async {
    await start(initialState: BluetoothLowEnergyStateArgs.unauthorized);
    final scanner = BluetoothLowEnergyScanner(manager: central);
    expect(await scanner.ensureReady(), BleReadiness.ready);
  });
}

GATTCharacteristicArgs _characteristic(int hashCode, String uuid) =>
    GATTCharacteristicArgs(
      hashCodeArgs: hashCode,
      uuidArgs: uuid,
      propertyNumbersArgs: <int>[GATTCharacteristicPropertyArgs.notify.index],
      descriptorsArgs: <GATTDescriptorArgs>[
        GATTDescriptorArgs(
          hashCodeArgs: hashCode + 100,
          uuidArgs: '00002902-0000-1000-8000-00805f9b34fb',
        ),
      ],
    );
