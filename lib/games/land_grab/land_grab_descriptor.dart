import 'package:bluetooth_connected_gaming/core/mini_game.dart';
import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_screen.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:flutter/material.dart';

/// Descriptor for Land Grab, the secret map-drawing game.
class LandGrabDescriptor implements MiniGameDescriptor {
  const LandGrabDescriptor();

  @override
  String get id => 'land_grab';

  @override
  String get title => 'Land Grab';

  @override
  bool get supportsMultiplayer => true;

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 2;

  @override
  Widget build(BuildContext context, {GameSession? session}) {
    // The lobby always supplies a session; the game needs a friend to outwit.
    if (session == null) return const _NeedsSession();
    return LandScreen(session: session);
  }
}

class _NeedsSession extends StatelessWidget {
  const _NeedsSession();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Land Grab')),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(NearPlaySpacing.xl),
          child: Text(
            'Land Grab needs a second player. Start it from the game list.',
            style: NearPlayText.body,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
