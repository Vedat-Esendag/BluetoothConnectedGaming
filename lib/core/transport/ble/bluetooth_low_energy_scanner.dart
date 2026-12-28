import 'dart:async';

import 'package:bluetooth_connected_gaming/core/display_name.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/ble_platform_gaps.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/ble_scanner.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/gatt_contract.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection.dart';
import 'package:bluetooth_low_energy/bluetooth_low_energy.dart' as ble;
import 'package:flutter/foundation.dart';

/// `bluetooth_low_energy`-backed [BleScanner] — the joiner half of the radio
/// layer (ADR-0009), and one of only two files in the app that import the BLE
/// package.
///
/// Tested against the plugin's own Dart classes with the native side mocked;
/// real radio behaviour is validated per the #26 smoke-test runbook.
class BluetoothLowEnergyScanner implements BleScanner {
  BluetoothLowEnergyScanner({ble.CentralManager? manager})
    : _manager = manager ?? ble.CentralManager();

  /// The largest ATT MTU Android accepts.
  static const int _largestMtu = 517;

  /// How long any one step of connecting may take. CoreBluetooth never gives up
  /// on a connect by itself, so a host that has gone would hang the lobby.
  static const Duration _stepTimeout = Duration(seconds: 10);

  /// Hosts reported per scan. More than any room holds; it bounds what a device
  /// cycling through made-up addresses can cost.
  static const int _maxDiscovered = 50;

  final ble.CentralManager _manager;

  final ble.UUID _serviceUuid = ble.UUID.fromString(GattContract.serviceUuid);
  final ble.UUID _stateUuid = ble.UUID.fromString(
    GattContract.stateCharacteristicUuid,
  );
  final ble.UUID _inputUuid = ble.UUID.fromString(
    GattContract.inputCharacteristicUuid,
  );

  /// Peripherals from the latest scan, by [DiscoveredHost.id].
  ///
  /// The plugin's own object has to be kept: a peripheral cannot be looked up
  /// again from its UUID (Android wants a MAC address, iOS has no lookup).
  final Map<String, ble.Peripheral> _discovered = <String, ble.Peripheral>{};

  /// The link being made or held. Only its owner may disconnect it.
  _Link? _link;

  @override
  Future<BleReadiness> ensureReady() => ensureBleReady(_manager);

  @override
  Stream<DiscoveredHost> scan({required Duration timeout}) {
    final controller = StreamController<DiscoveredHost>();
    final unnamed = <String>{};
    _discovered.clear();
    StreamSubscription<ble.DiscoveredEventArgs>? discoveredSub;
    Timer? deadline;

    Future<void> stop() async {
      deadline?.cancel();
      await discoveredSub?.cancel();
      discoveredSub = null;
      await stopScan();
    }

    controller.onCancel = stop;

    Future<void> start() async {
      // Subscribe before starting so no early advertisement is missed.
      discoveredSub = _manager.discovered.listen(
        (event) {
          final id = event.peripheral.uuid.toString();
          // An advertised name comes from an unauthenticated device that has
          // not connected yet — it never reaches a widget unscrubbed.
          final name = sanitizeDisplayName(
            event.advertisement.name,
            fallback: '',
          );
          // The name travels in a separate packet, so the first sighting may
          // lack it; report a host again only when its name turns up.
          final isNew = !_discovered.containsKey(id);
          if (!isNew && (name.isEmpty || !unnamed.remove(id))) return;
          if (isNew && _discovered.length >= _maxDiscovered) return;
          if (isNew && name.isEmpty) unnamed.add(id);
          _discovered[id] = event.peripheral;
          if (controller.isClosed) return;
          controller.add(
            DiscoveredHost(id: id, name: name, rssi: event.rssi),
          );
        },
        onError: (Object error, StackTrace _) {
          if (!controller.isClosed) controller.addError(_mapScanError(error));
        },
      );

      try {
        await _manager.startDiscovery(serviceUUIDs: <ble.UUID>[_serviceUuid]);
      } on Object catch (error) {
        if (!controller.isClosed) {
          controller.addError(_mapScanError(error));
          await controller.close();
        }
        return;
      }

      // The package scans until told to stop, so the timeout is ours to keep.
      deadline = Timer(timeout, () async {
        await stop();
        if (!controller.isClosed) await controller.close();
      });
    }

    unawaited(start());
    return controller.stream;
  }

  @override
  Future<void> stopScan() async {
    try {
      await _manager.stopDiscovery();
    } on Object catch (error) {
      // Stopping a scan that is not running is not worth surfacing.
      debugPrint('BluetoothLowEnergyScanner: stopDiscovery failed — $error');
    }
  }

  @override
  Future<PeerConnection> connect(String deviceId) async {
    final peripheral = _discovered[deviceId];
    if (peripheral == null) {
      throw const BleException(
        JoinFailureReason.connectionRefused,
        'not in the latest scan',
      );
    }
    await abandonConnect();
    final link = _link = _Link(peripheral);
    try {
      await _manager.connect(peripheral).timeout(_stepTimeout);
    } on Object catch (error) {
      // A connect that timed out is still pending; withdraw it.
      await _drop(link);
      throw BleException(JoinFailureReason.connectionRefused, '$error');
    }

    _CentralPeerConnection? connection;
    try {
      await _requestLargeMtu(peripheral);
      final services = await _manager
          .discoverGATT(peripheral)
          .timeout(_stepTimeout);
      final service = services.where((s) => s.uuid == _serviceUuid).firstOrNull;
      final stateCharacteristic = service?.characteristics
          .where((c) => c.uuid == _stateUuid)
          .firstOrNull;
      final inputCharacteristic = service?.characteristics
          .where((c) => c.uuid == _inputUuid)
          .firstOrNull;

      if (stateCharacteristic == null || inputCharacteristic == null) {
        throw const BleException(
          JoinFailureReason.characteristicDiscoveryFailed,
        );
      }

      // Listen before subscribing, and subscribe before returning, so no
      // early host frame is lost.
      connection = _CentralPeerConnection(
        manager: _manager,
        peripheral: peripheral,
        stateCharacteristic: stateCharacteristic,
        inputCharacteristic: inputCharacteristic,
        disconnect: () => _drop(link),
      );
      await _manager
          .setCharacteristicNotifyState(
            peripheral,
            stateCharacteristic,
            state: true,
          )
          .timeout(_stepTimeout);
      if (!identical(_link, link)) {
        throw const PeerConnectionClosed('abandoned while connecting');
      }
      return connection;
    } on BleException {
      await _drop(link);
      rethrow;
    } on Object catch (error) {
      // A GATT error after connect must not leave the device connected.
      await (connection?.close() ?? _drop(link));
      throw BleException(
        JoinFailureReason.characteristicDiscoveryFailed,
        '$error',
      );
    }
  }

  @override
  Future<void> abandonConnect() async {
    final link = _link;
    if (link != null) await _drop(link);
  }

  Future<void> _drop(_Link link) async {
    if (!identical(_link, link)) return;
    _link = null;
    await disconnectQuietly(() => _manager.disconnect(link.peripheral));
  }

  /// Android stays at 20-byte packets until asked for more; iOS negotiates by
  /// itself and has no such call. Failure only costs speed.
  Future<void> _requestLargeMtu(ble.Peripheral peripheral) async {
    try {
      await _manager
          .requestMTU(peripheral, mtu: _largestMtu)
          .timeout(_stepTimeout);
    } on Object catch (error) {
      debugPrint('BluetoothLowEnergyScanner: MTU request skipped — $error');
    }
  }

  Object _mapScanError(Object error) {
    // Best-effort: on Android a denied scan permission surfaces here. Refine
    // the classification against real devices (#26).
    final text = '$error'.toLowerCase();
    if (text.contains('permission') || text.contains('unauthorized')) {
      return const BleException(JoinFailureReason.permissionDenied);
    }
    return BleException(JoinFailureReason.unknown, '$error');
  }
}

/// One attempt at a link. Two attempts on the same host are different links.
class _Link {
  _Link(this.peripheral);

  final ble.Peripheral peripheral;
}

/// The joiner's side of the byte channel: writes go to the host's input
/// characteristic, inbound bytes arrive as notifications on the state
/// characteristic (ADR-0006).
class _CentralPeerConnection implements PeerConnection {
  _CentralPeerConnection({
    required ble.CentralManager manager,
    required ble.Peripheral peripheral,
    required this.stateCharacteristic,
    required this.inputCharacteristic,
    required Future<void> Function() disconnect,
  }) : _manager = manager,
       _peripheral = peripheral,
       _disconnect = disconnect {
    _notifiedSub = _manager.characteristicNotified.listen((event) {
      if (event.peripheral.uuid != _peripheral.uuid) return;
      if (event.characteristic.uuid != stateCharacteristic.uuid) return;
      _incoming.add(event.value);
    });

    _connectionSub = _manager.connectionStateChanged.listen((event) {
      if (event.peripheral.uuid != _peripheral.uuid) return;
      _setState(
        event.state == ble.ConnectionState.connected
            ? PeerConnectionState.connected
            : PeerConnectionState.disconnected,
      );
    });

    _mtuSub = eventsIfSupported(() => _manager.mtuChanged).listen((event) {
      if (event.peripheral.uuid != _peripheral.uuid) return;
      // The MTU includes ATT overhead; the usable write payload is smaller.
      _maxChunkBytes = (event.mtu - _attWriteOverhead).clamp(
        _minChunkBytes,
        _maxSensibleChunkBytes,
      );
    });

    unawaited(_refreshWriteLength());
  }

  /// ATT write-request header (opcode + handle).
  static const int _attWriteOverhead = 3;
  static const int _minChunkBytes = 20;
  static const int _maxSensibleChunkBytes = 512;

  final ble.CentralManager _manager;
  final ble.Peripheral _peripheral;
  final Future<void> Function() _disconnect;

  /// Host -> joiner notifications.
  final ble.GATTCharacteristic stateCharacteristic;

  /// Joiner -> host writes.
  final ble.GATTCharacteristic inputCharacteristic;

  final InboundByteBuffer _incoming = InboundByteBuffer();
  final StreamController<PeerConnectionState> _stateChanges =
      StreamController<PeerConnectionState>.broadcast();

  StreamSubscription<ble.GATTCharacteristicNotifiedEventArgs>? _notifiedSub;
  StreamSubscription<ble.PeripheralConnectionStateChangedEventArgs>?
  _connectionSub;
  StreamSubscription<ble.PeripheralMTUChangedEventArgs>? _mtuSub;

  PeerConnectionState _state = PeerConnectionState.connected;
  int _maxChunkBytes = _minChunkBytes;

  @override
  String get peerId => _peripheral.uuid.toString();

  @override
  PeerConnectionState get state => _state;

  @override
  Stream<PeerConnectionState> get stateChanges => _stateChanges.stream;

  @override
  Stream<Uint8List> get incomingBytes => _incoming.stream;

  @override
  int get maxChunkBytes => _maxChunkBytes;

  @override
  Future<void> send(Uint8List chunk) async {
    if (_state != PeerConnectionState.connected) {
      throw const PeerConnectionClosed('peripheral link is down');
    }
    // Writes *with response* are what makes the stream ordered and reliable,
    // which the framing layer depends on (ADR-0010).
    await _manager.writeCharacteristic(
      _peripheral,
      inputCharacteristic,
      value: chunk,
      type: ble.GATTCharacteristicWriteType.withResponse,
    );
  }

  @override
  Future<void> close() async {
    await _notifiedSub?.cancel();
    await _connectionSub?.cancel();
    await _mtuSub?.cancel();
    _setState(PeerConnectionState.disconnected);
    await _disconnect();
    _incoming.close();
    if (!_stateChanges.isClosed) await _stateChanges.close();
  }

  Future<void> _refreshWriteLength() async {
    try {
      final length = await _manager.getMaximumWriteLength(
        _peripheral,
        type: ble.GATTCharacteristicWriteType.withResponse,
      );
      _maxChunkBytes = length.clamp(_minChunkBytes, _maxSensibleChunkBytes);
    } on Object catch (error) {
      // Fall back to the unnegotiated minimum: slower, never wrong.
      debugPrint('_CentralPeerConnection: MTU query failed — $error');
    }
  }

  void _setState(PeerConnectionState next) {
    if (_state == next) return;
    _state = next;
    if (!_stateChanges.isClosed) _stateChanges.add(next);
  }
}
