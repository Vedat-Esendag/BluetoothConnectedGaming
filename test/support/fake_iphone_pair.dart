import 'dart:async';
import 'dart:typed_data';

import 'package:bluetooth_low_energy/bluetooth_low_energy.dart';
import 'package:flutter_test/flutter_test.dart';

/// Two iPhones in one process: whatever the host's Bluetooth stack publishes,
/// the joiner's stack can find, connect to and write to.
///
/// Unlike the loopback double, this sits *below* the radio adapters, and it
/// copies the behaviour of `bluetooth_low_energy` on iOS that they have to live
/// with: the calls and events the plugin lacks there throw, a notification
/// needs a published service, and a disconnect of a dead link never returns.
class FakeIPhonePair {
  FakeIPhonePair() {
    host = FakeHostRadio._(this);
    joiner = FakeJoinerRadio._(this);
  }

  /// The hosting phone's peripheral role.
  late final FakeHostRadio host;

  /// The joining phone's central role.
  late final FakeJoinerRadio joiner;

  /// Largest value one notification or write may carry.
  static const int payloadLimit = 182;

  final _Peer _hostPhone = _Peer('11111111-2222-3333-4444-555555555555');
  final _Peer _joinerPhone = _Peer('66666666-7777-8888-9999-000000000000');

  /// Whether bytes still get through. Turning this off is an app killed or
  /// carried away: neither side is told anything.
  bool inRange = true;

  static void _checkFits(Uint8List value) {
    if (value.length > payloadLimit) throw StateError('value too long');
  }

  bool _connected = false;
  bool _subscribed = false;

  void _unsubscribe() {
    if (!_subscribed) return;
    _subscribed = false;
    host._notifyState.add(
      GATTCharacteristicNotifyStateChangedEventArgs(
        _joinerPhone,
        host._published!.characteristics.first,
        false,
      ),
    );
  }
}

/// iOS `CBPeripheralManager`, as the plugin presents it.
class FakeHostRadio extends Fake implements PeripheralManager {
  FakeHostRadio._(this._pair);

  final FakeIPhonePair _pair;
  final _notifyState =
      StreamController<
        GATTCharacteristicNotifyStateChangedEventArgs
      >.broadcast();
  final _writes =
      StreamController<GATTCharacteristicWriteRequestedEventArgs>.broadcast();

  GATTService? _published;

  /// What is on air, or null when not advertising.
  Advertisement? advertisement;

  @override
  BluetoothLowEnergyState get state => BluetoothLowEnergyState.poweredOn;

  @override
  Stream<GATTCharacteristicNotifyStateChangedEventArgs>
  get characteristicNotifyStateChanged => _notifyState.stream;

  @override
  Stream<GATTCharacteristicWriteRequestedEventArgs>
  get characteristicWriteRequested => _writes.stream;

  @override
  Stream<CentralConnectionStateChangedEventArgs> get connectionStateChanged =>
      throw UnsupportedError('not supported on Darwin');

  @override
  Stream<CentralMTUChangedEventArgs> get mtuChanged =>
      throw UnsupportedError('not supported on Darwin');

  @override
  Future<void> addService(GATTService service) async => _published = service;

  @override
  Future<void> removeAllServices() async => _published = null;

  /// How long going on air takes.
  Duration startDelay = Duration.zero;

  @override
  Future<void> startAdvertising(Advertisement advertisement) async {
    if (startDelay > Duration.zero) await Future<void>.delayed(startDelay);
    this.advertisement = advertisement;
  }

  @override
  Future<void> stopAdvertising() async => advertisement = null;

  @override
  Future<void> disconnect(Central central) =>
      throw UnsupportedError('not supported on Darwin');

  @override
  Future<int> getMaximumNotifyLength(Central central) async =>
      FakeIPhonePair.payloadLimit;

  @override
  Future<void> respondWriteRequest(GATTWriteRequest request) async =>
      (request as _WriteRequest).answered.complete();

  @override
  Future<void> respondWriteRequestWithError(
    GATTWriteRequest request, {
    required GATTError error,
  }) async => (request as _WriteRequest).answered.completeError(error);

  @override
  Future<void> notifyCharacteristic(
    Central central,
    GATTCharacteristic characteristic, {
    required Uint8List value,
  }) async {
    if (_published == null) throw StateError('unknown characteristic');
    FakeIPhonePair._checkFits(value);
    if (!_pair.inRange || !_pair._subscribed) return;
    _pair.joiner._notified.add(
      GATTCharacteristicNotifiedEventArgs(
        _pair._hostPhone,
        characteristic,
        value,
      ),
    );
  }
}

/// iOS `CBCentralManager`, as the plugin presents it.
class FakeJoinerRadio extends Fake implements CentralManager {
  FakeJoinerRadio._(this._pair);

  final FakeIPhonePair _pair;
  final _discovered = StreamController<DiscoveredEventArgs>.broadcast();
  final _connection =
      StreamController<PeripheralConnectionStateChangedEventArgs>.broadcast();
  final _notified =
      StreamController<GATTCharacteristicNotifiedEventArgs>.broadcast();

  @override
  BluetoothLowEnergyState get state => BluetoothLowEnergyState.poweredOn;

  @override
  Stream<DiscoveredEventArgs> get discovered => _discovered.stream;

  @override
  Stream<PeripheralConnectionStateChangedEventArgs>
  get connectionStateChanged => _connection.stream;

  @override
  Stream<GATTCharacteristicNotifiedEventArgs> get characteristicNotified =>
      _notified.stream;

  @override
  Stream<PeripheralMTUChangedEventArgs> get mtuChanged =>
      throw UnsupportedError('not supported on Darwin');

  @override
  Future<void> startDiscovery({List<UUID>? serviceUUIDs}) async {
    final advertisement = _pair.host.advertisement;
    if (advertisement == null || !_pair.inRange) return;
    // CoreBluetooth only reports hosts advertising what was asked for.
    if (!serviceUUIDs!.every(advertisement.serviceUUIDs.contains)) return;
    // The name is in the scan response, so the first sighting has none.
    for (final name in <String?>[null, advertisement.name]) {
      _discovered.add(
        DiscoveredEventArgs(_pair._hostPhone, -40, Advertisement(name: name)),
      );
    }
  }

  @override
  Future<void> stopDiscovery() async {}

  @override
  Future<Peripheral> getPeripheral(String address) =>
      throw UnsupportedError('not supported on Darwin');

  @override
  Future<int> requestMTU(Peripheral peripheral, {required int mtu}) =>
      throw UnsupportedError('not supported on Darwin');

  @override
  Future<int> getMaximumWriteLength(
    Peripheral peripheral, {
    required GATTCharacteristicWriteType type,
  }) async => FakeIPhonePair.payloadLimit;

  @override
  Future<void> connect(Peripheral peripheral) {
    // CoreBluetooth waits for a missing peripheral for ever.
    if (!_pair.inRange) return Completer<void>().future;
    _pair._connected = true;
    return Future<void>.value();
  }

  /// How often a disconnect was asked for.
  int disconnects = 0;

  @override
  Future<void> disconnect(Peripheral peripheral) {
    disconnects++;
    if (!_pair.inRange || !_pair._connected) return Completer<void>().future;
    _pair
      .._connected = false
      .._unsubscribe();
    return Future<void>.value();
  }

  @override
  Future<List<GATTService>> discoverGATT(Peripheral peripheral) async =>
      <GATTService>[?_pair.host._published];

  @override
  Future<void> setCharacteristicNotifyState(
    Peripheral peripheral,
    GATTCharacteristic characteristic, {
    required bool state,
  }) async {
    _pair._subscribed = state;
    _pair.host._notifyState.add(
      GATTCharacteristicNotifyStateChangedEventArgs(
        _pair._joinerPhone,
        characteristic,
        state,
      ),
    );
  }

  @override
  Future<void> writeCharacteristic(
    Peripheral peripheral,
    GATTCharacteristic characteristic, {
    required Uint8List value,
    required GATTCharacteristicWriteType type,
  }) {
    FakeIPhonePair._checkFits(value);
    final request = _WriteRequest(value);
    if (_pair.inRange) {
      _pair.host._writes.add(
        GATTCharacteristicWriteRequestedEventArgs(
          _pair._joinerPhone,
          characteristic,
          request,
        ),
      );
    }
    return request.answered.future;
  }
}

class _Peer implements Peripheral, Central {
  _Peer(String id) : uuid = UUID.fromString(id);

  @override
  final UUID uuid;
}

class _WriteRequest implements GATTWriteRequest {
  _WriteRequest(this.value);

  final Completer<void> answered = Completer<void>();

  @override
  final Uint8List value;

  @override
  int get offset => 0;
}
