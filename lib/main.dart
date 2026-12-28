import 'package:bluetooth_connected_gaming/core/mini_game_registry.dart';
import 'package:bluetooth_connected_gaming/games/coinflip/coinflip_descriptor.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_descriptor.dart';
import 'package:bluetooth_connected_gaming/shell/game_list_screen.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_theme.dart';
import 'package:flutter/material.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  _registerGames();
  runApp(const NearPlayApp());
}

void _registerGames() {
  MiniGameRegistry.instance
    ..register(const PoolDescriptor())
    ..register(const CoinFlipDescriptor());
  // Register additional mini-games here — one line each.
}

/// The app shell: a themed [MaterialApp] over the game list.
class NearPlayApp extends StatelessWidget {
  const NearPlayApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NearPlay',
      theme: buildNearPlayTheme(),
      home: const GameListScreen(),
    );
  }
}
