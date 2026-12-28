import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/games/pool/pool_game.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_rules_engine.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_simulation.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_table_event.dart';
import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PoolGame', () {
    test('a fresh game lets player one shoot', () {
      final game = PoolGame();
      expect(game.canShoot, isTrue);
      expect(
        game.stateNotifier.value,
        const PoolGameState(currentPlayer: PoolPlayer.one, isBreak: true),
      );
    });

    test('no shot may be queued while the table is settling', () {
      final game = PoolGame()..shoot(const ShotCommand(angle: 0, power: 1));
      expect(game.canShoot, isFalse);
    });

    test('resetGame restores a clean, shootable opening state', () {
      final game = PoolGame()..shoot(const ShotCommand(angle: 0, power: 0.5));
      expect(game.canShoot, isFalse);

      game.resetGame();

      expect(game.canShoot, isTrue);
      expect(
        game.stateNotifier.value,
        const PoolGameState(currentPlayer: PoolPlayer.one, isBreak: true),
      );
    });

    /// Run [game] until the balls stop.
    void playOut(PoolGame game) {
      do {
        game.update(PoolSimulation.fixedDt);
      } while (!game.canShoot && !game.gameState.isGameOver);
    }

    test('the breaker may move the cue ball, but only behind the line', () {
      final game = PoolGame();
      expect(game.canPlaceCue, isTrue);
      expect(game.startPlacing(-5, 0), isTrue);
      game
        ..movePlacing(3, 2)
        ..endPlacing();
      final cue = game.snapshot.balls.first;
      expect((cue.x, cue.y), (-5.0, 2.0));
      // It still points at the rack.
      expect(AimPreview.trace(game.snapshot, game.aim!.angle)!.targetId, 1);
    });

    test('the cue points somewhere legal, turns, and shoots once pulled', () {
      final events = <PoolTableEvent>[];
      final game = PoolGame()..onTableEvent = events.add;
      expect(game.aim!.angle, closeTo(0, 1e-9));
      game
        ..turnAim(0.01)
        ..strike();
      expect(game.canShoot, isTrue, reason: 'not drawn back');

      game
        ..power = 0.8
        ..strike();
      expect(game.canShoot, isFalse);
      expect(events, isEmpty, reason: 'the cue has not landed');
      playOut(game);

      expect(
        events.first,
        const PoolTableEvent(PoolTableEventKind.cueStrike, 0.8),
      );
      final kinds = events.map((event) => event.kind).toSet();
      expect(kinds, contains(PoolTableEventKind.ballHit));
      expect(kinds, contains(PoolTableEventKind.cushionHit));
      expect(
        events.where((e) => e.kind == PoolTableEventKind.ballDrop).length,
        greaterThanOrEqualTo(game.gameState.pocketed.length),
      );
      expect(game.gameState.isBreak, isFalse);
    });

    test('a scratched cue ball is seen to drop before it comes back', () {
      final game = PoolGame();
      expect(game.startPlacing(-5, 0), isTrue);
      game
        ..movePlacing(-9, -4)
        ..endPlacing()
        ..shoot(const ShotCommand(angle: -3 * math.pi / 4, power: 0.07));
      var framesDown = 0;
      while (!game.canShoot) {
        game.update(PoolSimulation.fixedDt);
        if (game.snapshot.balls.first.pocketed) framesDown++;
      }
      expect(game.gameState.lastFoul, PoolFoul.scratch);
      expect(framesDown, greaterThan(15));
    });

    test('keeps score from one game to the next', () {
      final over = PoolRulesEngine()
        ..applyShot(const ShotOutcome(firstBallStruck: 1))
        ..applyShot(const ShotOutcome(firstBallStruck: 1, pocketed: <int>{8}));
      final game = PoolGame(rules: over);
      expect(game.gameState.gamesWonBy(PoolPlayer.one), 1);
      game.rematch();
      expect(game.gameState.gamesWonBy(PoolPlayer.one), 1);
      expect(game.gameState.gamesWonBy(PoolPlayer.two), 0);
      expect(game.gameState.isBreak, isTrue);
    });
  });
}
