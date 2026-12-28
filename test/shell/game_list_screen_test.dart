import 'package:bluetooth_connected_gaming/core/bluetooth_service.dart';
import 'package:bluetooth_connected_gaming/core/mini_game.dart';
import 'package:bluetooth_connected_gaming/core/mini_game_registry.dart';
import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/shell/game_list_screen.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockBluetooth extends Mock implements BluetoothService {}

/// Single player, so opening it skips the lobby and its radio.
class _SoloGame implements MiniGameDescriptor {
  const _SoloGame(this.id, this.title);

  @override
  final String id;

  @override
  final String title;

  @override
  String get tagline => 'All about $title';

  @override
  String get artwork => 'assets/pool/rack.webp';

  @override
  String? get backdrop => null;

  @override
  bool get supportsMultiplayer => false;

  @override
  int get minPlayers => 1;

  @override
  int get maxPlayers => 1;

  @override
  Widget build(BuildContext context, {GameSession? session}) =>
      Text('$title started');
}

void main() {
  setUp(() {
    MiniGameRegistry.instance
      ..reset()
      ..register(const _SoloGame('a', 'Marbles'))
      ..register(const _SoloGame('b', 'Skittles'));
  });
  tearDown(MiniGameRegistry.instance.reset);

  Future<void> show(WidgetTester tester) {
    final bluetooth = _MockBluetooth();
    when(() => bluetooth.isReady).thenReturn(true);
    return tester.pumpWidget(
      MaterialApp(
        theme: buildNearPlayTheme(),
        home: GameListScreen(bluetooth: bluetooth),
      ),
    );
  }

  testWidgets('the first game opens from its Play button', (tester) async {
    await show(tester);
    expect(find.text('All about Marbles'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);

    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    expect(find.text('Marbles started'), findsOneWidget);
  });

  testWidgets('every other game opens from its row', (tester) async {
    await show(tester);
    await tester.ensureVisible(find.text('Skittles'));
    await tester.tap(find.text('Skittles'));
    await tester.pumpAndSettle();
    expect(find.text('Skittles started'), findsOneWidget);
  });
}
