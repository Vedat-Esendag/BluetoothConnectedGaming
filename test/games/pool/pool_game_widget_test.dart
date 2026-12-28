import 'package:bluetooth_connected_gaming/games/pool/pool_game.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_game_widget.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_tip_control.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('builds standalone (no external Scaffold) like the real route', (
    tester,
  ) async {
    // Mirrors how main.dart pushes the game: a bare MaterialPageRoute with no
    // surrounding Scaffold/Material. The widget must supply its own — otherwise
    // the HUD's Material widgets (Chip/Card) throw "No Material widget found".
    await tester.pumpWidget(const MaterialApp(home: PoolGameWidget()));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(PoolGameWidget), findsOneWidget);
    expect(find.textContaining('Player 1'), findsOneWidget);
  });

  testWidgets('a short drag never shoots; a real one does', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PoolGameWidget()));
    await tester.pump();
    final game = tester
        .widget<GameWidget<PoolGame>>(find.byType(GameWidget<PoolGame>))
        .game!;
    const start = Offset(300, 300);

    // A stray touch.
    await tester.dragFrom(start, const Offset(0, 22));
    await tester.pump(const Duration(milliseconds: 200));
    expect(game.isMoving, isFalse);

    // Pulled back, then returned to where it began: cancelled.
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(-120, 0));
    expect(game.aim, isNotNull);
    await gesture.moveBy(const Offset(120, 0));
    expect(game.aim, isNull);
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 200));
    expect(game.isMoving, isFalse);

    // Interrupted by the system while aiming.
    final interrupted = await tester.startGesture(start);
    await interrupted.moveBy(const Offset(-120, 0));
    expect(game.aim, isNotNull);
    await interrupted.cancel();
    await tester.pump(const Duration(milliseconds: 200));
    expect(game.isMoving, isFalse);

    await tester.dragFrom(start, const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(game.isMoving, isTrue);
  });

  testWidgets('the tip control sets spin and tops out at its edge', (
    tester,
  ) async {
    var tip = Offset.zero;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: PoolTipControl(tip: tip, onChanged: (value) => tip = value),
        ),
      ),
    );
    final center = tester.getCenter(find.byType(PoolTipControl));

    await tester.dragFrom(center, const Offset(0, 300));
    expect(tip.dy, closeTo(-1, 1e-9), reason: 'low on the ball is draw');
    expect(tip.distance, lessThanOrEqualTo(1 + 1e-9));
  });
}
