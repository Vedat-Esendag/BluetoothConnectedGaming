import 'package:bluetooth_connected_gaming/core/bluetooth_service.dart';
import 'package:bluetooth_connected_gaming/core/mini_game.dart';
import 'package:bluetooth_connected_gaming/core/mini_game_registry.dart';
import 'package:bluetooth_connected_gaming/shell/lobby/lobby_screen.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:bluetooth_connected_gaming/shell/widgets/bluetooth_banner.dart';
import 'package:flutter/material.dart';

/// The home screen: every registered mini-game, and nothing about any of them
/// specifically — the shell reads `MiniGameRegistry` and never a game's
/// internals, which is what keeps adding a game a one-line change.
///
/// The first game registered gets the large picture.
class GameListScreen extends StatelessWidget {
  const GameListScreen({this.bluetooth, super.key});

  /// Injectable for tests; defaults to the app-wide service.
  final BluetoothService? bluetooth;

  static void _open(BuildContext context, MiniGameDescriptor game) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => game.supportsMultiplayer
              // A multiplayer game goes through the lobby, which produces the
              // live session and hands it to `game.build` (#17).
              ? LobbyScreen(game: game)
              : game.build(context),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final games = MiniGameRegistry.instance.games;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            NearPlaySpacing.margin,
            NearPlaySpacing.sm,
            NearPlaySpacing.margin,
            NearPlaySpacing.xxl,
          ),
          children: <Widget>[
            Semantics(
              header: true,
              child: const Text('NearPlay', style: NearPlayText.display),
            ),
            BluetoothBanner(service: bluetooth),
            for (final (i, game) in games.indexed)
              if (i == 0)
                _Featured(game: game, onPlay: () => _open(context, game))
              else
                _GameRow(game: game, onTap: () => _open(context, game)),
          ],
        ),
      ),
    );
  }
}

class _Featured extends StatelessWidget {
  const _Featured({required this.game, required this.onPlay});

  final MiniGameDescriptor game;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: NearPlaySpacing.xl),
      child: Column(
        children: <Widget>[
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 340),
            child: Image.asset(game.artwork, excludeFromSemantics: true),
          ),
          const SizedBox(height: NearPlaySpacing.lg),
          Row(
            children: <Widget>[
              Expanded(
                child: _Names(game: game, titleStyle: NearPlayText.title),
              ),
              const SizedBox(width: NearPlaySpacing.lg),
              FilledButton(
                onPressed: onPlay,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: NearPlaySpacing.xxl - NearPlaySpacing.xs,
                  ),
                ),
                child: Text('Play', semanticsLabel: 'Play ${game.title}'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GameRow extends StatelessWidget {
  const _GameRow({required this.game, required this.onTap});

  static const double _picture = 104;

  final MiniGameDescriptor game;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Row(
            children: <Widget>[
              Image.asset(
                game.artwork,
                width: _picture,
                height: _picture,
                excludeFromSemantics: true,
              ),
              const SizedBox(width: NearPlaySpacing.lg),
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(minHeight: _picture + 8),
                  decoration: const BoxDecoration(
                    border: Border(
                      top: BorderSide(color: NearPlayColors.border, width: 0.5),
                    ),
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: _Names(
                          game: game,
                          titleStyle: NearPlayText.subtitle,
                        ),
                      ),
                      const Icon(
                        Icons.arrow_forward_ios,
                        size: 16,
                        color: NearPlayColors.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Names extends StatelessWidget {
  const _Names({required this.game, required this.titleStyle});

  final MiniGameDescriptor game;
  final TextStyle titleStyle;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(game.title, style: titleStyle),
        Text(game.tagline, style: NearPlayText.detail),
      ],
    );
  }
}
