import 'dart:async';

import 'package:bluetooth_connected_gaming/core/display_name.dart';
import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/core/session/handshake.dart';
import 'package:bluetooth_connected_gaming/core/session/screen_awake.dart';
import 'package:bluetooth_connected_gaming/core/session/session_launcher.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/ble_host.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/ble_scanner.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection.dart';
import 'package:flutter/foundation.dart';

/// The lobby flow as observable state. Sealed so the UI switches exhaustively
/// over every outcome.
sealed class LobbyState {
  const LobbyState();
}

/// Nothing started: the user picks Host or Join.
class LobbyIdle extends LobbyState {
  const LobbyIdle();
}

/// Advertising and waiting for a joiner to arrive.
class LobbyHosting extends LobbyState {
  const LobbyHosting(this.displayName);

  /// The name being advertised, shown so the user can read it out.
  final String displayName;
}

/// Scanning for hosts; [hosts] grows as they are discovered.
class LobbyScanning extends LobbyState {
  const LobbyScanning(this.hosts);

  /// Hosts found so far, deduplicated by id.
  final List<DiscoveredHost> hosts;
}

/// A link is being established and the handshake exchanged.
class LobbyConnecting extends LobbyState {
  const LobbyConnecting(this.peerLabel);

  /// What to call the other device while connecting.
  final String peerLabel;
}

/// A session is live and the game can start.
class LobbyReady extends LobbyState {
  const LobbyReady(this.session);

  /// The established session, handed to the game.
  final GameSession session;
}

/// The flow failed; [message] is user-facing and [canRetry] drives the button.
class LobbyFailed extends LobbyState {
  const LobbyFailed(this.message, {this.canRetry = true});

  /// What went wrong, in words a player can act on.
  final String message;

  /// Whether retrying could plausibly help.
  final bool canRetry;
}

/// Drives host-and-join to a live [GameSession] (#6, #13, #17).
///
/// Depends only on the [BleHost] / [BleScanner] interfaces and a
/// [SessionLauncher], so the whole flow — including both failure paths — is
/// unit-testable with fakes and no Bluetooth hardware.
class LobbyController extends ChangeNotifier {
  LobbyController({
    required BleHost host,
    required BleScanner scanner,
    required String gameId,
    SessionLauncher launcher = const SessionLauncher(),
    ScreenAwake screenAwake = const ScreenAwake(),
  }) : _host = host,
       _scanner = scanner,
       _gameId = gameId,
       _launcher = launcher,
       _screenAwake = screenAwake;

  /// How long to look for hosts before giving up.
  static const Duration scanTimeout = Duration(seconds: 10);

  final BleHost _host;
  final BleScanner _scanner;
  final String _gameId;
  final SessionLauncher _launcher;
  final ScreenAwake _screenAwake;

  final List<DiscoveredHost> _hosts = <DiscoveredHost>[];
  StreamSubscription<DiscoveredHost>? _scanSub;
  StreamSubscription<PeerConnection>? _hostSub;

  /// The link being turned into a session, so that cancelling can close it.
  PeerConnection? _launching;

  /// Bumped whenever the player starts or abandons something. Work begun under
  /// an older number has been abandoned and must clean up, not report.
  int _attempt = 0;
  bool _disposed = false;
  bool _heldAwake = false;

  LobbyState _state = const LobbyIdle();

  /// The current flow state.
  LobbyState get state => _state;

  /// Advertise under [displayName] and wait for a joiner (#6, host path).
  Future<void> startHosting(String displayName) async {
    if (_state is LobbyHosting || _state is LobbyConnecting) return;
    final name = sanitizeDisplayName(displayName, fallback: 'Player');
    final attempt = ++_attempt;

    final readiness = await _host.ensureReady();
    if (attempt != _attempt) return;
    if (readiness != BleReadiness.ready) {
      _set(_readinessFailure(readiness));
      return;
    }

    await _hostSub?.cancel();
    if (attempt != _attempt) return;
    // Take the first joiner and stop advertising: NearPlay is a two-device
    // game, so a second joiner has nothing to join.
    _hostSub = _host.connections.listen(
      (connection) => unawaited(_onJoinerArrived(connection, name)),
      onError: (Object error) => _set(_hostFailure(error)),
    );
    await _advertise(name, attempt);
  }

  Future<void> _advertise(String name, int attempt) async {
    _set(LobbyHosting(name));
    try {
      await _host.startAdvertising(name);
    } on Object catch (error) {
      if (attempt == _attempt) _set(_hostFailure(error));
    }
  }

  /// Scan for hosts (#6, join path).
  Future<void> startScanning() async {
    if (_state is LobbyScanning || _state is LobbyConnecting) return;
    _hosts.clear();
    final attempt = ++_attempt;

    final readiness = await _scanner.ensureReady();
    if (attempt != _attempt) return;
    if (readiness != BleReadiness.ready) {
      _set(_readinessFailure(readiness));
      return;
    }

    _set(const LobbyScanning(<DiscoveredHost>[]));
    await _scanSub?.cancel();
    if (attempt != _attempt) return;
    _scanSub = _scanner
        .scan(timeout: scanTimeout)
        .listen(
          _onHostDiscovered,
          onError: _onScanError,
          onDone: _onScanDone,
        );
  }

  /// Connect to [discovered] and launch the session as the client.
  Future<void> join(DiscoveredHost discovered, String localName) async {
    if (_state is LobbyConnecting || _state is LobbyReady) return;
    final attempt = ++_attempt;
    _set(
      LobbyConnecting(
        discovered.name.isNotEmpty ? discovered.name : fallbackPeerName,
      ),
    );
    // A running scan would compete with the connection for the radio.
    await _stopScanning();

    final PeerConnection connection;
    try {
      connection = await _scanner.connect(discovered.id);
    } on Object catch (error) {
      final reason = error is BleException
          ? error.reason
          : JoinFailureReason.connectionRefused;
      if (attempt == _attempt) _set(LobbyFailed(_joinMessage(reason)));
      return;
    }

    if (attempt != _attempt) {
      await connection.close();
      return;
    }
    await _launch(connection, PeerRole.client, localName, attempt);
  }

  /// Abandon whatever is in flight and return to the initial choice.
  Future<void> cancel() async {
    _attempt++;
    final launching = _launching;
    _launching = null;
    final hostSub = _hostSub;
    _hostSub = null;
    _set(const LobbyIdle());
    // All started before waiting for any: a joiner arriving now must not get
    // in, and the player may already be starting something new.
    await Future.wait<void>(<Future<void>>[
      ?hostSub?.cancel(),
      ?launching?.close(),
      _scanner.abandonConnect(),
      _stopScanning(),
      _host.stopAdvertising(),
    ]);
  }

  Future<void> _onJoinerArrived(
    PeerConnection connection,
    String localName,
  ) async {
    if (_state is LobbyConnecting || _state is LobbyReady) return;
    final attempt = ++_attempt;
    _set(const LobbyConnecting(fallbackPeerName));
    await _host.stopAccepting();
    if (attempt != _attempt) {
      await connection.close();
      return;
    }
    await _launch(connection, PeerRole.host, localName, attempt);
  }

  Future<void> _launch(
    PeerConnection connection,
    PeerRole role,
    String localName,
    int attempt,
  ) async {
    _launching = connection;
    try {
      final session = await _launcher.launch(
        connection: connection,
        role: role,
        localName: localName,
        gameId: _gameId,
      );
      if (attempt != _attempt) {
        await session.transport.disconnect();
        return;
      }
      _set(LobbyReady(session));
    } on HandshakeException catch (error) {
      if (attempt != _attempt) return;
      if (role == PeerRole.host) {
        // Anyone nearby can connect, by mistake or to be a nuisance. The friend
        // being waited for may still come, so keep the seat open.
        await _advertise(localName, attempt);
        return;
      }
      _set(LobbyFailed(_handshakeMessage(error.failure)));
    } on Object {
      if (attempt != _attempt) return;
      _set(const LobbyFailed('Could not start the game. Try again.'));
    } finally {
      if (identical(_launching, connection)) _launching = null;
    }
  }

  void _onHostDiscovered(DiscoveredHost host) {
    final index = _hosts.indexWhere((h) => h.id == host.id);
    if (index >= 0) {
      _hosts[index] = host;
    } else {
      _hosts.add(host);
    }
    _set(LobbyScanning(List<DiscoveredHost>.unmodifiable(_hosts)));
  }

  void _onScanError(Object error, StackTrace stackTrace) {
    final reason = error is BleException
        ? error.reason
        : JoinFailureReason.unknown;
    _set(LobbyFailed(_joinMessage(reason)));
  }

  void _onScanDone() {
    // Only fall to "no host found" if the scan ran clean to completion: if a
    // host was found we are already showing it, and if it errored we are
    // already showing that.
    if (_state is LobbyScanning && _hosts.isEmpty) {
      _set(LobbyFailed(_joinMessage(JoinFailureReason.noHostFound)));
    }
  }

  Future<void> _stopScanning() async {
    final scanSub = _scanSub;
    _scanSub = null;
    await Future.wait<void>(<Future<void>>[
      ?scanSub?.cancel(),
      _scanner.stopScan(),
    ]);
  }

  LobbyFailed _readinessFailure(BleReadiness readiness) {
    return switch (readiness) {
      BleReadiness.ready => const LobbyFailed('Something went wrong.'),
      BleReadiness.unsupported => const LobbyFailed(
        "This device doesn't support Bluetooth, so it can't play NearPlay.",
        canRetry: false,
      ),
      BleReadiness.poweredOff => const LobbyFailed(
        'Bluetooth is off. Turn it on to play.',
      ),
      BleReadiness.unauthorized => const LobbyFailed(
        'NearPlay needs Bluetooth permission. Enable it in Settings, then '
        'try again.',
      ),
    };
  }

  LobbyFailed _hostFailure(Object error) {
    if (error is! BleHostException) {
      return const LobbyFailed('Could not start hosting. Try again.');
    }
    return switch (error.reason) {
      HostFailureReason.bluetoothUnsupported => const LobbyFailed(
        "This device doesn't support Bluetooth, so it can't play NearPlay.",
        canRetry: false,
      ),
      HostFailureReason.bluetoothOff => const LobbyFailed(
        'Bluetooth is off. Turn it on to host a game.',
      ),
      HostFailureReason.permissionDenied => const LobbyFailed(
        'NearPlay needs Bluetooth permission to host. Enable it in Settings, '
        'then try again.',
      ),
      HostFailureReason.advertisingFailed => const LobbyFailed(
        "This device can't advertise a game. Try joining instead.",
      ),
      HostFailureReason.unknown => const LobbyFailed(
        'Could not start hosting. Try again.',
      ),
    };
  }

  String _joinMessage(JoinFailureReason reason) {
    return switch (reason) {
      JoinFailureReason.bluetoothUnsupported =>
        "This device doesn't support Bluetooth.",
      JoinFailureReason.bluetoothOff =>
        'Bluetooth is off. Turn it on to find a game.',
      JoinFailureReason.permissionDenied =>
        'NearPlay needs Bluetooth permission. Enable it in Settings, then '
            'try again.',
      JoinFailureReason.noHostFound =>
        'No game found nearby. Make sure your friend has tapped Host.',
      JoinFailureReason.connectionRefused =>
        'Could not connect to that host. Try again.',
      JoinFailureReason.characteristicDiscoveryFailed =>
        "That device isn't hosting NearPlay. Try another.",
      JoinFailureReason.unknown => 'Something went wrong. Try again.',
    };
  }

  String _handshakeMessage(HandshakeFailure failure) {
    return switch (failure) {
      HandshakeFailure.timedOut =>
        "Connected, but the other player didn't respond. Try again.",
      HandshakeFailure.disconnected =>
        'The other player disconnected before the game started.',
      HandshakeFailure.roleConflict =>
        'You both tapped Host. One of you needs to tap Join.',
      HandshakeFailure.gameMismatch =>
        'You each picked a different game. Pick the same one and try again.',
    };
  }

  void _set(LobbyState state) {
    if (_disposed) return;
    _state = state;
    _holdAwake(state is! LobbyIdle && state is! LobbyFailed);
    notifyListeners();
  }

  /// The lobby stays mounted under the match, so its state covers both.
  void _holdAwake(bool on) {
    if (_heldAwake == on) return;
    _heldAwake = on;
    unawaited(_screenAwake.hold(on: on));
  }

  @override
  void dispose() {
    _disposed = true;
    _attempt++;
    _holdAwake(false);
    unawaited(_launching?.close());
    unawaited(_scanSub?.cancel());
    unawaited(_hostSub?.cancel());
    unawaited(_scanner.stopScan());
    unawaited(_releaseRadio());
    super.dispose();
  }

  /// End a session still running, then the radio it runs on: in that order, or
  /// the goodbye has no link left to travel over.
  Future<void> _releaseRadio() async {
    if (_state case LobbyReady(:final session)) {
      await session.transport.disconnect();
    }
    await _scanner.abandonConnect();
    await _host.dispose();
  }
}
