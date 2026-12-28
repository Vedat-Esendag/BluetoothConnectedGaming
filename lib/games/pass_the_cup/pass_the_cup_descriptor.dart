import 'package:bluetooth_connected_gaming/core/mini_game.dart';
import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_screen.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:flutter/material.dart';

/// Descriptor for Pass the Cup, the bluffing dice game.
class PassTheCupDescriptor implements MiniGameDescriptor {
  const PassTheCupDescriptor();

  @override
  String get id => 'pass_the_cup';

  @override
  String get title => 'Pass the Cup';

  @override
  bool get supportsMultiplayer => true;

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 2;

  @override
  Widget build(BuildContext context, {GameSession? session}) {
    // The lobby always supplies a session; there is no one to bluff without it.
    if (session == null) return const _NeedsSession();
    return CupScreen(session: session);
  }
}

class _NeedsSession extends StatelessWidget {
  const _NeedsSession();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pass the Cup')),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(NearPlaySpacing.xl),
          child: Text(
            'Pass the Cup needs a second player. Start it from the game list.',
            style: NearPlayText.body,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
