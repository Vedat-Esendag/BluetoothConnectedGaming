import 'dart:async';

import 'package:bluetooth_connected_gaming/core/transport/ble/ble_host.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/ble_platform_gaps.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/ble_scanner.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/gatt_contract.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection.dart';
import 'package:bluetooth_low_energy/bluetooth_low_energy.dart' as ble;
import 'package:flutter/foundation.dart';

/// `bluetooth_low_energy`-backed [BleHost] — the host half of the radio layer
/// (#7, ADR-0009). The other of the two files that import the BLE package.
///
/// Publishes ADR-0006's service with its two characteristics, advertises the
/// service UUID, and hands out a [PeerConnection] once a joiner has connected
/// *and* subscribed to the state characteristic. Subscription is the real
/// readiness signal: until the joiner enables notifications the host has no way
/// to push a frame, so emitting earlier would hand out a half-open channel.
///
/// Tested against the plugin's own Dart classes with the native side mocked;
/// real radio behaviour is validated per the #26 runbook.
class BluetoothLowEnergyHost implements BleHost {
  BluetoothLowEnergyHost({ble.PeripheralManager? manager})
    : _manager = manager ?? ble.PeripheralManager();

  /// How long the radio may take to go on air before hosting has failed.
  static const Duration _startTimeout = Duration(seconds: 5);

  final ble.PeripheralManager _manager;

  final ble.UUID _serviceUuid = ble.UUID.fromString(GattContract.serviceUuid);

  late final ble.GATTCharacteristic _stateCharacteristic =
      ble.GATTCharacteristic.mutable(
        uuid: ble.UUID.fromString(GattContract.stateCharacteristicUuid),
        properties: const <ble.GATTCharacteristicProperty>[
          ble.GATTCharacteristicProperty.notify,
        ],
        // Notify-only: a joiner must never be able to read back or overwrite
        // authoritative state, only receive what the host pushes (ADR-0003).
        permissions: const <ble.GATTCharacteristicPermission>[],
        descriptors: const <ble.GATTDescriptor>[],
      );

  late final ble.GATTCharacteristic _inputCharacteristic =
      ble.GATTCharacteristic.mutable(
        uuid: ble.UUID.fromString(GattContract.inputCharacteristicUuid),
        properties: const <ble.GATTCharacteristicProperty>[
          ble.GATTCharacteristicProperty.write,
        ],
        permissions: const <ble.GATTCharacteristicPermission>[
          ble.GATTCharacteristicPermission.write,
        ],
        descriptors: const <ble.GATTDescriptor>[],
      );

  final StreamController<PeerConnection> _connections =
      StreamController<PeerConnection>.broadcast();

  /// The one joiner this host is serving. NearPlay is a two-device game, so a
  /// second central has nothing to join and is disconnected on arrival.
  _HostPeerConnection? _joiner;
  String? _joinerId;

  StreamSubscription<ble.GATTCharacteristicNotifyStateChangedEventArgs>?
  _notifySub;
  StreamSubscription<ble.GATTCharacteristicWriteRequestedEventArgs>? _writeSub;
  StreamSubscription<ble.CentralConnectionStateChangedEventArgs>?
  _connectionSub;
  StreamSubscription<ble.CentralMTUChangedEventArgs>? _mtuSub;

  /// Everyone connected, seated or not. Only filled where the platform reports
  /// connections, which is also where a central can be disconnected.
  final Map<String, ble.Central> _connected = <String, ble.Central>{};

  bool _advertising = false;

  /// Whether a new joiner may still take the seat.
  bool _accepting = false;

  /// Tail of the queue of advertising calls. The plugin tracks one start at a
  /// time, so stopping and hosting again quickly must not overlap.
  Future<void> _radio = Future<void>.value();

  @override
  Stream<PeerConnection> get connections => _connections.stream;

  @override
  Future<BleReadiness> ensureReady() => ensureBleReady(_manager);

  @override
  Future<void> startAdvertising(String displayName) {
    _accepting = true;
    return _queue(() async {
      // Stopped again before its turn came, or already on air.
      if (!_accepting || _advertising) return;
      _listen();
      _advertising = true;
      try {
        await _goOnAir(displayName).timeout(_startTimeout);
      } on Object catch (error) {
        _accepting = false;
        // A start that timed out may still go through; take it back.
        await _goOffAir();
        throw BleHostException(HostFailureReason.advertisingFailed, '$error');
      }
    });
  }

  Future<void> _goOnAir(String displayName) async {
    // Republish from scratch: a stale service from a previous session would
    // advertise characteristics this host is no longer serving.
    await _manager.removeAllServices();
    await _manager.addService(
      ble.GATTService(
        uuid: _serviceUuid,
        isPrimary: true,
        includedServices: const <ble.GATTService>[],
        characteristics: <ble.GATTCharacteristic>[
          _stateCharacteristic,
          _inputCharacteristic,
        ],
      ),
    );
    // The service UUID must be in the advertisement itself, not only in the
    // GATT table — iOS centrals can only scan by advertised service
    // (ADR-0006).
    await _manager.startAdvertising(
      ble.Advertisement(
        name: displayName,
        serviceUUIDs: <ble.UUID>[_serviceUuid],
      ),
    );
  }

  @override
  Future<void> stopAdvertising() {
    _accepting = false;
    return _queue(_goOffAir);
  }

  Future<void> _goOffAir() async {
    if (!_advertising) return;
    _advertising = false;
    try {
      await _manager.stopAdvertising();
    } on Object catch (error) {
      debugPrint('BluetoothLowEnergyHost: stopAdvertising failed — $error');
    }
  }

  Future<void> _queue(Future<void> Function() call) {
    final queued = _radio.then((_) => call());
    // One failed call must not fail the ones behind it.
    _radio = queued.catchError((Object _) {});
    return queued;
  }

  @override
  Future<void> stopAccepting() async {
    // The service must stay: the accepted joiner's frames travel over it.
    // Newcomers are refused in [_onJoinerReady] instead.
    await stopAdvertising();
  }

  @override
  Future<void> dispose() async {
    await stopAdvertising();
    await _notifySub?.cancel();
    await _writeSub?.cancel();
    await _connectionSub?.cancel();
    await _mtuSub?.cancel();
    final joiner = _joiner;
    _joiner = null;
    _joinerId = null;
    await joiner?.close();
    try {
      await _manager.removeAllServices();
    } on Object catch (error) {
      debugPrint('BluetoothLowEnergyHost: removeAllServices failed — $error');
    }
    if (!_connections.isClosed) await _connections.close();
  }

  void _listen() {
    _notifySub ??= _manager.characteristicNotifyStateChanged.listen((event) {
      if (event.characteristic.uuid != _stateCharacteristic.uuid) return;
      final id = event.central.uuid.toString();
      if (event.state) {
        _onJoinerReady(event.central, id);
      } else {
        // The joiner turned notifications off: it can no longer be sent state,
        // so the session is over as far as the host is concerned.
        unawaited(_dropCentral(id));
      }
    });

    _writeSub ??= _manager.characteristicWriteRequested.listen((event) {
      final id = event.central.uuid.toString();

      if (event.characteristic.uuid != _inputCharacteristic.uuid) {
        // Nothing else on this service is writable.
        unawaited(_rejectWrite(event.request, ble.GATTError.writeNotPermitted));
        return;
      }
      if (event.request.offset != 0) {
        // Frames are a byte stream, not an addressable value: a long write at
        // an offset would be reassembled as if it were the next chunk.
        unawaited(_rejectWrite(event.request, ble.GATTError.invalidOffset));
        return;
      }
      if (id != _joinerId) {
        unawaited(
          _rejectWrite(event.request, ble.GATTError.insufficientAuthorization),
        );
        return;
      }

      // Deliver *before* awaiting anything. Stream listeners do not await the
      // future they return, so two write events would otherwise race and
      // deliver in whatever order their platform round-trips resolved —
      // reordering chunks and corrupting the framed stream (ADR-0010).
      _joiner?.deliver(event.request.value);
      // Answer separately: an unanswered write stalls the joiner.
      unawaited(_respond(event.request));
    });

    // iOS has no host-side connection event; a joiner that leaves shows up as
    // an unsubscribe, handled above.
    _connectionSub ??=
        eventsIfSupported(
          () => _manager.connectionStateChanged,
        ).listen((event) {
          final id = event.central.uuid.toString();
          if (event.state == ble.ConnectionState.disconnected) {
            _connected.remove(id);
            unawaited(_dropCentral(id));
          } else {
            _connected[id] = event.central;
            if (!_accepting && id != _joinerId) {
              unawaited(_disconnectCentral(event.central));
            }
          }
        });

    _mtuSub ??= eventsIfSupported(() => _manager.mtuChanged).listen((event) {
      if (event.central.uuid.toString() != _joinerId) return;
      _joiner?.updateMtu(event.mtu);
    });
  }

  void _onJoinerReady(ble.Central central, String id) {
    if (id == _joinerId) return;
    if (_joiner != null || !_accepting) {
      // Already playing someone, or no longer hosting. Stopping advertising
      // does not stop the GATT server accepting a central that saw an earlier
      // advertisement, so the refusal has to be enforced here.
      unawaited(_disconnectCentral(central));
      return;
    }

    final connection = _HostPeerConnection(
      manager: _manager,
      central: central,
      stateCharacteristic: _stateCharacteristic,
      onClosed: () {
        if (_joinerId != id) return;
        _joiner = null;
        _joinerId = null;
      },
    );
    _joiner = connection;
    _joinerId = id;
    _disconnectStrangers();
    unawaited(connection.refreshNotifyLength());
    if (!_connections.isClosed) _connections.add(connection);
  }

  Future<void> _dropCentral(String id) async {
    if (id != _joinerId) return;
    final connection = _joiner;
    _joiner = null;
    _joinerId = null;
    await connection?.close();
  }

  /// Nobody but the joiner has business on the link during a match, not even
  /// connected and idle: Android buffers what they write before asking us.
  void _disconnectStrangers() {
    for (final MapEntry(key: id, value: central) in _connected.entries) {
      if (id != _joinerId) unawaited(_disconnectCentral(central));
    }
  }

  Future<void> _disconnectCentral(ble.Central central) =>
      disconnectQuietly(() => _manager.disconnect(central));

  Future<void> _respond(ble.GATTWriteRequest request) async {
    try {
      await _manager.respondWriteRequest(request);
    } on Object catch (error) {
      debugPrint('BluetoothLowEnergyHost: respondWriteRequest failed — $error');
    }
  }

  Future<void> _rejectWrite(
    ble.GATTWriteRequest request,
    ble.GATTError error,
  ) async {
    try {
      await _manager.respondWriteRequestWithError(request, error: error);
    } on Object catch (failure) {
      debugPrint('BluetoothLowEnergyHost: rejecting a write failed — $failure');
    }
  }
}

/// The host's side of the byte channel: inbound bytes are writes the joiner
/// makes to the input characteristic, outbound bytes are notifications on the
/// state characteristic (ADR-0006).
class _HostPeerConnection implements PeerConnection {
  _HostPeerConnection({
    required ble.PeripheralManager manager,
    required ble.Central central,
    required this.stateCharacteristic,
    required VoidCallback onClosed,
  }) : _manager = manager,
       _central = central,
       _onClosed = onClosed;

  /// ATT notification header (opcode + handle).
  static const int _attNotifyOverhead = 3;
  static const int _minChunkBytes = 20;
  static const int _maxSensibleChunkBytes = 512;

  final ble.PeripheralManager _manager;
  final ble.Central _central;
  final VoidCallback _onClosed;

  /// Host -> joiner notifications.
  final ble.GATTCharacteristic stateCharacteristic;

  final InboundByteBuffer _incoming = InboundByteBuffer();
  final StreamController<PeerConnectionState> _stateChanges =
      StreamController<PeerConnectionState>.broadcast();

  PeerConnectionState _state = PeerConnectionState.connected;
  int _maxChunkBytes = _minChunkBytes;

  @override
  String get peerId => _central.uuid.toString();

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
      throw const PeerConnectionClosed('central link is down');
    }
    await _manager.notifyCharacteristic(
      _central,
      stateCharacteristic,
      value: chunk,
    );
  }

  /// Push bytes the joiner wrote onto the inbound stream.
  void deliver(Uint8List bytes) => _incoming.add(bytes);

  /// Re-clamp the chunk size after an MTU renegotiation.
  void updateMtu(int mtu) {
    _maxChunkBytes = (mtu - _attNotifyOverhead).clamp(
      _minChunkBytes,
      _maxSensibleChunkBytes,
    );
  }

  /// Ask the platform how many bytes fit in one notification.
  Future<void> refreshNotifyLength() async {
    try {
      final length = await _manager.getMaximumNotifyLength(_central);
      _maxChunkBytes = length.clamp(_minChunkBytes, _maxSensibleChunkBytes);
    } on Object catch (error) {
      debugPrint('_HostPeerConnection: notify-length query failed — $error');
    }
  }

  @override
  Future<void> close() async {
    _onClosed();
    if (_state != PeerConnectionState.disconnected) {
      _state = PeerConnectionState.disconnected;
      if (!_stateChanges.isClosed) {
        _stateChanges.add(PeerConnectionState.disconnected);
      }
    }
    await disconnectQuietly(() => _manager.disconnect(_central));
    _incoming.close();
    if (!_stateChanges.isClosed) await _stateChanges.close();
  }
}
