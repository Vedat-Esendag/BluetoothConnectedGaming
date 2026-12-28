import 'package:bluetooth_connected_gaming/games/pool/pool_hud.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_power_control.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_rules_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PoolHud', () {
    testWidgets('shows whose turn it is while the game is ongoing', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PoolHud(
              state: const PoolGameState(currentPlayer: PoolPlayer.one),
              onRematch: () {},
              onLeave: () {},
            ),
          ),
        ),
      );

      expect(find.textContaining('Player 1'), findsOneWidget);
      expect(find.text('Rematch'), findsNothing);
    });

    testWidgets('announces the winner and a working rematch button', (
      tester,
    ) async {
      var rematched = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PoolHud(
              state: const PoolGameState(
                currentPlayer: PoolPlayer.two,
                winner: PoolPlayer.two,
              ),
              onRematch: () => rematched = true,
              onLeave: () {},
            ),
          ),
        ),
      );

      expect(find.textContaining('Player 2'), findsWidgets);
      expect(find.textContaining('win'), findsOneWidget);

      await tester.tap(find.text('Rematch'));
      expect(rematched, isTrue);
    });

    Future<void> show(
      WidgetTester tester,
      PoolGameState state, {
      PoolPlayer? localSeat,
    }) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PoolHud(
            state: state,
            onRematch: () {},
            onLeave: () {},
            localSeat: localSeat,
            hostName: 'Vedat',
            guestName: 'Sam',
          ),
        ),
      ),
    );

    testWidgets('tells both players what the foul was', (tester) async {
      const state = PoolGameState(
        currentPlayer: PoolPlayer.two,
        lastFoul: PoolFoul.wrongBallFirst,
        ballInHand: true,
      );

      await show(tester, state, localSeat: PoolPlayer.one);
      expect(find.text('Foul: You hit the wrong ball first.'), findsOneWidget);

      await show(tester, state, localSeat: PoolPlayer.two);
      expect(
        find.text(
          'Foul: Vedat hit the wrong ball first. '
          'Drag the cue ball to move it.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('tells each player which balls are theirs', (tester) async {
      const state = PoolGameState(
        currentPlayer: PoolPlayer.one,
        groups: <PoolPlayer, BallGroup>{
          PoolPlayer.one: BallGroup.solids,
          PoolPlayer.two: BallGroup.stripes,
        },
        pocketed: <int>{1, 2, 3, 4, 5, 6, 7, 9},
      );

      await show(tester, state, localSeat: PoolPlayer.one);
      expect(
        find.bySemanticsLabel('You: on the 8-ball, to shoot'),
        findsOneWidget,
      );

      await show(tester, state, localSeat: PoolPlayer.two);
      expect(find.bySemanticsLabel('You: stripes, 6 left'), findsOneWidget);
    });

    testWidgets('shows the power of a shot instead of older news', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PoolHud(
            state: const PoolGameState(
              currentPlayer: PoolPlayer.one,
              lastFoul: PoolFoul.scratch,
            ),
            onRematch: () {},
            onLeave: () {},
            canShoot: true,
          ),
        ),
      );
      expect(find.textContaining('Foul'), findsOneWidget);

      final bar = tester.getRect(find.byType(PoolPowerControl));
      final finger = await tester.startGesture(bar.center);
      await finger.moveBy(Offset(-bar.width, 0));
      await tester.pump();
      expect(find.text('100%'), findsOneWidget);
      expect(find.textContaining('Foul'), findsNothing);
      await finger.up();
    });

    testWidgets('the power bar gives way when there is nothing to do', (
      tester,
    ) async {
      double opacity() => tester
          .widget<AnimatedOpacity>(
            find.descendant(
              of: find.byType(PoolPowerControl),
              matching: find.byType(AnimatedOpacity),
            ),
          )
          .opacity;

      await show(tester, const PoolGameState(currentPlayer: PoolPlayer.one));
      expect(opacity(), 0);

      await show(
        tester,
        const PoolGameState(
          currentPlayer: PoolPlayer.one,
          lastFoul: PoolFoul.scratch,
        ),
      );
      expect(opacity(), 1);
    });

    testWidgets('keeps the match score once a game has been won', (
      tester,
    ) async {
      await show(tester, const PoolGameState(currentPlayer: PoolPlayer.one));
      expect(find.text('0'), findsNothing);

      await show(
        tester,
        const PoolGameState(
          currentPlayer: PoolPlayer.one,
          winner: PoolPlayer.one,
          gamesWon: <PoolPlayer, int>{PoolPlayer.one: 3, PoolPlayer.two: 2},
        ),
        localSeat: PoolPlayer.two,
      );
      // In the bar and on the card.
      expect(find.text('3'), findsNWidgets(2));
      expect(find.text('2'), findsNWidgets(2));
      expect(
        find.bySemanticsLabel('You: any ball, games won: 2'),
        findsOneWidget,
      );
    });

    testWidgets('says why a game was lost', (tester) async {
      await show(
        tester,
        const PoolGameState(
          currentPlayer: PoolPlayer.one,
          winner: PoolPlayer.two,
        ),
      );
      expect(find.text('Vedat potted the 8-ball too early.'), findsOneWidget);
    });
  });
}
