import 'dart:async';

import 'package:bluetooth_connected_gaming/core/transport/ble/ble_readiness_mapping.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/ble_scanner.dart';
import 'package:bluetooth_low_energy/bluetooth_low_energy.dart' as ble;
import 'package:flutter/foundation.dart';

/// How long to wait for the adapter state to catch up with a permission grant.
const Duration _grantSettleTimeout = Duration(seconds: 2);

/// Ask for Bluetooth permission if needed and report the resulting readiness.
///
/// - iOS prompts by itself and has no request API: `authorize` throws there, so
///   "unauthorized" is final until the player visits Settings.
/// - Android reports the grant before the adapter state is refreshed (that
///   happens on app resume), so a grant waits for the next state change.
Future<BleReadiness> ensureBleReady(
  ble.BluetoothLowEnergyManager manager,
) async {
  if (manager.state == ble.BluetoothLowEnergyState.unauthorized) {
    // Listen first: the refresh may land before `authorize` returns.
    final refreshed = manager.stateChanged.first;
    if (await _authorize(manager)) {
      // Timed from the grant, not from the prompt the player is reading.
      await Future.any<void>(<Future<void>>[
        refreshed,
        Future<void>.delayed(_grantSettleTimeout),
      ]);
    }
  }
  return readinessFrom(manager.state);
}

Future<bool> _authorize(ble.BluetoothLowEnergyManager manager) async {
  try {
    return await manager.authorize();
    // The plugin signals "not on this platform" with an Error, not an Exception.
    // ignore: avoid_catching_errors
  } on UnsupportedError {
    return false;
  }
}

/// The stream [read] returns, or an empty one where the platform lacks it.
///
/// CoreBluetooth has no MTU event, and no connection event on the host side;
/// the plugin's getters throw there rather than returning a silent stream.
Stream<T> eventsIfSupported<T>(Stream<T> Function() read) {
  try {
    return read();
    // See [_authorize].
    // ignore: avoid_catching_errors
  } on UnsupportedError {
    return Stream<T>.empty();
  }
}

/// How long to wait for the radio to confirm a disconnect.
const Duration _disconnectTimeout = Duration(seconds: 2);

/// Ask the radio to drop a link, without letting it hold anything up.
///
/// iOS cannot drop a joiner from the host side, and it never answers a
/// disconnect for a link that has already died.
Future<void> disconnectQuietly(Future<void> Function() disconnect) async {
  try {
    await disconnect().timeout(_disconnectTimeout);
  } on Object catch (error) {
    debugPrint('BLE disconnect not confirmed — $error');
  }
}

/// Inbound bytes, held until the transport starts listening.
///
/// The peer can write as soon as the link is up, which is before the lobby has
/// wrapped the connection in a transport; a broadcast stream would lose its
/// handshake. The peer is untrusted, so what it can make us hold is bounded:
/// past [maxHeldBytes] the stream errors, which ends the session.
class InboundByteBuffer {
  /// Far more than a handshake, far less than a memory problem.
  static const int maxHeldBytes = 4096;

  final StreamController<Uint8List> _controller = StreamController<Uint8List>();
  int _heldBytes = 0;

  /// The bytes in arrival order. Single-subscription.
  Stream<Uint8List> get stream => _controller.stream;

  /// Queue or deliver [bytes].
  void add(Uint8List bytes) {
    if (_controller.isClosed) return;
    if (!_controller.hasListener) {
      _heldBytes += bytes.length;
      if (_heldBytes > maxHeldBytes) {
        _controller.addError(StateError('peer flooded an unopened link'));
        close();
        return;
      }
    }
    _controller.add(bytes);
  }

  /// End the stream. Not awaitable: with no listener, "done" never arrives.
  void close() => unawaited(_controller.close());
}
