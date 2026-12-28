import 'dart:async';

import 'package:bluetooth_connected_gaming/core/display_name.dart';
import 'package:bluetooth_connected_gaming/core/mini_game.dart';
import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/core/session/session_launcher.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/ble_host.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/ble_scanner.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/bluetooth_low_energy_host.dart';
import 'package:bluetooth_connected_gaming/core/transport/ble/bluetooth_low_energy_scanner.dart';
import 'package:bluetooth_connected_gaming/shell/lobby/lobby_controller.dart';
import 'package:bluetooth_connected_gaming/shell/lobby/lobby_layout.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';

/// Host-or-join for one mini-game (#6), ending in a live session handed to the
/// game (#17).
///
/// Both players see the same screen and one of them taps Host. Everything
/// downstream — advertising or scanning, connecting, the handshake — is
/// [LobbyController]'s; this widget only renders its state and collects a name.
class LobbyScreen extends StatefulWidget {
  const LobbyScreen({
    required this.game,
    this.host,
    this.scanner,
    this.launcher,
    super.key,
  });

  /// The game this session is for.
  final MiniGameDescriptor game;

  /// Injectable radio backends; the real adapters are used when omitted, so
  /// tests can drive the whole flow without Bluetooth hardware.
  final BleHost? host;
  final BleScanner? scanner;

  /// Injectable session launcher, so a test can reach the hand-off without
  /// standing up a second device to answer the handshake.
  final SessionLauncher? launcher;

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  late final LobbyController _controller = LobbyController(
    host: widget.host ?? BluetoothLowEnergyHost(),
    scanner: widget.scanner ?? BluetoothLowEnergyScanner(),
    gameId: widget.game.id,
    launcher: widget.launcher ?? const SessionLauncher(),
  );
  final TextEditingController _nameField = TextEditingController(
    text: 'Player',
  );

  bool _handedOff = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_onStateChanged)
      ..dispose();
    _nameField.dispose();
    super.dispose();
  }

  /// Hand the live session to the game exactly once.
  void _onStateChanged() {
    final state = _controller.state;
    if (state is! LobbyReady || _handedOff) return;
    _handedOff = true;
    unawaited(_openGame(state.session));
  }

  /// Push the game *over* the lobby rather than replacing it.
  ///
  /// This is load-bearing, not a navigation preference. On the host side the
  /// radio is owned by this screen's controller, and the connection handed to
  /// the game is the same object the `BleHost` is serving — so replacing this
  /// route would dispose the controller, dispose the host, and close the
  /// connection the game had just been given. The lobby therefore stays
  /// mounted underneath for as long as the match lasts.
  Future<void> _openGame(GameSession session) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => widget.game.build(context, session: session),
      ),
    );

    // Back from the game — either it ended or the player navigated out of a
    // still-live match. Either way the session is over, and saying so is what
    // stops the peer sitting there believing the game is still running.
    await session.transport.disconnect();
    if (!mounted) return;
    _handedOff = false;
    await _controller.cancel();
  }

  String get _name => sanitizeDisplayName(_nameField.text, fallback: 'Player');

  void _host() => unawaited(_controller.startHosting(_name));
  void _scan() => unawaited(_controller.startScanning());
  void _cancel() => unawaited(_controller.cancel());
  void _join(DiscoveredHost host) => unawaited(_controller.join(host, _name));

  @override
  Widget build(BuildContext context) {
    final backdrop = widget.game.backdrop;
    return Scaffold(
      body: LobbyLayout(
        picture: backdrop == null
            ? Image.asset(widget.game.artwork, excludeFromSemantics: true)
            : Image.asset(
                backdrop,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                excludeFromSemantics: true,
              ),
        isFullBleed: backdrop != null,
        sheet: ListenableBuilder(
          listenable: _controller,
          builder: (context, _) => _buildState(_controller.state),
        ),
      ),
    );
  }

  Widget _buildState(LobbyState state) {
    return switch (state) {
      LobbyIdle() => _chooser(),
      LobbyHosting(:final displayName) => _waiting(
        title: 'Waiting for a player',
        detail:
            'Ask them to open ${widget.game.title} and tap Join. '
            'You appear as "$displayName".',
        onCancel: _cancel,
      ),
      LobbyScanning(:final hosts) => _hostList(hosts),
      LobbyConnecting(:final peerLabel) => _waiting(
        title: 'Connecting',
        detail: 'Setting up the game with $peerLabel…',
      ),
      LobbyReady() => _waiting(title: 'Starting', detail: 'Here we go…'),
      LobbyFailed(:final message, :final canRetry) => _failure(
        message,
        canRetry: canRetry,
      ),
    };
  }

  Widget _chooser() {
    return _content(
      title: widget.game.title,
      detail: 'Two phones, no internet. One of you hosts, the other joins.',
      children: <Widget>[
        DecoratedBox(
          decoration: const BoxDecoration(
            color: NearPlayColors.canvas,
            borderRadius: NearPlayRadius.groupBorder,
          ),
          child: TextField(
            controller: _nameField,
            maxLength: maxDisplayNameLength,
            textInputAction: TextInputAction.done,
            textCapitalization: TextCapitalization.words,
            style: NearPlayText.label,
            decoration: const InputDecoration(
              prefixIcon: Padding(
                padding: EdgeInsets.symmetric(horizontal: NearPlaySpacing.lg),
                child: Text('Your name', style: NearPlayText.body),
              ),
              prefixIconConstraints: BoxConstraints(),
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(
                vertical: NearPlaySpacing.lg - 1,
              ),
              counterText: '',
            ),
          ),
        ),
        const SizedBox(height: NearPlaySpacing.lg),
        FilledButton(onPressed: _host, child: const Text('Host a game')),
        const SizedBox(height: NearPlaySpacing.md),
        TextButton(onPressed: _scan, child: const Text('Join a game')),
      ],
    );
  }

  /// A title and a sentence, over whatever the player can do next.
  Widget _content({
    required String title,
    required String detail,
    List<Widget> children = const <Widget>[],
    bool isBusy = false,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          liveRegion: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(child: Text(title, style: NearPlayText.title)),
                  if (isBusy) const CupertinoActivityIndicator(radius: 12),
                ],
              ),
              const SizedBox(height: NearPlaySpacing.xs),
              Text(detail, style: NearPlayText.body),
            ],
          ),
        ),
        if (children.isNotEmpty) const SizedBox(height: NearPlaySpacing.xl),
        ...children,
      ],
    );
  }

  Widget _waiting({
    required String title,
    required String detail,
    VoidCallback? onCancel,
  }) => _content(
    title: title,
    detail: detail,
    isBusy: true,
    children: <Widget>[
      if (onCancel != null)
        TextButton(onPressed: onCancel, child: const Text('Cancel')),
    ],
  );

  Widget _hostList(List<DiscoveredHost> hosts) {
    if (hosts.isEmpty) {
      return _waiting(
        title: 'Looking for a game',
        detail: 'Make sure your friend has tapped Host.',
        onCancel: _cancel,
      );
    }
    return _content(
      title: 'Nearby games',
      detail: 'Pick the person you want to play.',
      isBusy: true,
      children: <Widget>[
        Material(
          color: NearPlayColors.canvas,
          borderRadius: NearPlayRadius.groupBorder,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: <Widget>[
              for (final (i, host) in hosts.indexed) ...<Widget>[
                if (i > 0) const _RowDivider(),
                _HostTile(host: host, onTap: () => _join(host)),
              ],
            ],
          ),
        ),
        const SizedBox(height: NearPlaySpacing.lg),
        TextButton(onPressed: _cancel, child: const Text('Cancel')),
      ],
    );
  }

  Widget _failure(String message, {required bool canRetry}) => _content(
    title: 'That didn’t work',
    detail: message,
    children: <Widget>[
      if (canRetry) FilledButton(onPressed: _cancel, child: const Text('Back')),
    ],
  );
}

/// A line between two rows, starting where their text does.
class _RowDivider extends StatelessWidget {
  const _RowDivider();

  @override
  Widget build(BuildContext context) => const Divider(
    height: 0.5,
    thickness: 0.5,
    indent: _HostTile.textStart,
    endIndent: NearPlaySpacing.lg,
    color: NearPlayColors.border,
  );
}

class _HostTile extends StatelessWidget {
  const _HostTile({required this.host, required this.onTap});

  static const double _avatar = 44;
  static const double textStart =
      NearPlaySpacing.lg + _avatar + NearPlaySpacing.md;

  final DiscoveredHost host;
  final VoidCallback onTap;

  /// Rough distance cue from signal strength. Deliberately coarse: RSSI is
  /// noisy, and the only question a player has is "is that the phone next to
  /// me?".
  String get _proximity {
    if (host.rssi >= -55) return 'Right here';
    if (host.rssi >= -75) return 'Nearby';
    return 'Far away';
  }

  @override
  Widget build(BuildContext context) {
    final name = host.name.isNotEmpty ? host.name : 'Unnamed game';
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(NearPlaySpacing.lg),
            child: Row(
              children: <Widget>[
                Container(
                  width: _avatar,
                  height: _avatar,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[Color(0xFF9BA0AE), Color(0xFF70757F)],
                    ),
                  ),
                  child: const Icon(Icons.person, color: Color(0xFFFFFFFF)),
                ),
                const SizedBox(width: NearPlaySpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        name,
                        style: NearPlayText.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(_proximity, style: NearPlayText.detail),
                    ],
                  ),
                ),
                const SizedBox(width: NearPlaySpacing.sm),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: NearPlaySpacing.lg,
                    vertical: NearPlaySpacing.sm,
                  ),
                  decoration: const ShapeDecoration(
                    shape: StadiumBorder(),
                    color: NearPlayColors.accentTint,
                  ),
                  child: Text(
                    'Join',
                    style: NearPlayText.label.copyWith(
                      color: NearPlayColors.onAccentTint,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
