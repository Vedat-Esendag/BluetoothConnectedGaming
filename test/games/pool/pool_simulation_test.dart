import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_rules_engine.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_simulation.dart';
import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PoolSimulation', () {
    test('racks 16 balls (cue + 15), none pocketed, cue ball id 0', () {
      final sim = PoolSimulation();
      final snap = sim.snapshot();

      expect(snap.balls.length, 16);
      expect(snap.balls.where((b) => b.pocketed), isEmpty);
      expect(snap.balls.first.id, 0);
    });

    test('striking the cue ball moves it along the aim direction', () {
      final sim = PoolSimulation();
      final startX = sim.snapshot().balls.first.x;

      // Strike along +x; check motion in the first few ticks, before the cue
      // ball can travel far enough to collide and rebound.
      sim.step(const [ShotCommand(angle: 0, power: 1)]);
      for (var i = 0; i < 10; i++) {
        sim.step();
      }

      expect(sim.snapshot().balls.first.x, greaterThan(startX));
    });

    test('comes to rest after a strike (damping works)', () {
      final sim = PoolSimulation()
        ..step(const [ShotCommand(angle: 0.3, power: 1)]);
      for (var i = 0; i < 1200; i++) {
        sim.step();
      }
      expect(sim.isAtRest, isTrue);
    });

    test('is deterministic: same commands produce identical snapshots', () {
      PoolSnapshotSeq run() {
        final sim = PoolSimulation();
        final frames = <String>[];
        sim.step(const [ShotCommand(angle: 0.02, power: 1, side: 0.4)]);
        for (var i = 0; i < 300; i++) {
          frames.add(sim.step().toString());
        }
        return frames;
      }

      expect(run(), run());
    });

    test('a pocketed cue ball can be respawned back into play', () {
      final sim = PoolSimulation();

      // Fire the cue straight into the bottom-left corner pocket.
      const toBottomLeftCorner = -3 * math.pi / 4;
      sim.step(const [ShotCommand(angle: toBottomLeftCorner, power: 1)]);
      var cuePocketed = false;
      for (var i = 0; i < 600 && !cuePocketed; i++) {
        cuePocketed = sim.step().balls.first.pocketed;
      }
      expect(cuePocketed, isTrue, reason: 'cue should fall into the corner');

      sim.respawnCue();
      expect(sim.snapshot().balls.first.pocketed, isFalse);
    });

    test('the rack has the 8 in the middle and mixed back corners', () {
      final balls = PoolSimulation().snapshot().balls;
      expect(balls[8].y, closeTo(0, 1e-6));
      expect(balls[8].x, greaterThan(balls[1].x));

      final backRow = balls.skip(1).toList()
        ..sort((a, b) => b.x.compareTo(a.x));
      final corners = backRow.take(5).toList()
        ..sort((a, b) => a.y.compareTo(b.y));
      expect(
        BallGroup.solids.ids.contains(corners.first.id),
        isNot(BallGroup.solids.ids.contains(corners.last.id)),
      );
    });

    test('a hard break spreads the rack', () {
      final sim = PoolSimulation()..placeCue(-5, 0.4);
      _playOut(sim, ShotCommand(angle: math.atan2(-0.4, 10), power: 1));
      final moved = sim.snapshot().balls.skip(1).where((ball) {
        final before = PoolSimulation().snapshot().balls[ball.id];
        return ball.pocketed ||
            (ball.x - before.x).abs() + (ball.y - before.y).abs() > 1;
      });
      expect(moved.length, greaterThan(10));
    });

    test('a soft shot stops promptly', () {
      final sim = PoolSimulation();
      final steps = _playOut(
        sim,
        const ShotCommand(angle: math.pi, power: 0.05),
      );
      expect(steps, lessThan(3 * 60));
    });

    test('a cushion counts only after the first ball is struck', () {
      final sim = PoolSimulation()..beginShot();
      _playOut(sim, const ShotCommand(angle: math.pi, power: 0.05));
      expect(sim.firstBallStruck, isNull);
      expect(sim.snapshot().balls.first.x, isNot(-5));
      expect(sim.railContacted, isFalse);

      sim.beginShot();
      _playOut(sim, const ShotCommand(angle: 0, power: 0.8));
      expect(sim.firstBallStruck, isNotNull);
      expect(sim.railContacted, isTrue);
    });

    test('shooting into a ball the cue ball rests against strikes it', () {
      int? struck(double angle) {
        final sim = PoolSimulation();
        final apex = sim.snapshot().balls[1];
        expect(sim.placeCue(apex.x - 0.5901, apex.y), isTrue);
        return (sim
              ..beginShot()
              ..step(<ShotCommand>[ShotCommand(angle: angle, power: 0.1)]))
            .firstBallStruck;
      }

      expect(struck(0.3), 1);
      expect(struck(math.pi), isNull, reason: 'shot away from it');
    });

    group('pockets', () {
      /// Whether the cue ball, alone in its half, drops when rolled from
      /// ([x], [y]) towards ([toX], [toY]).
      bool drops(double x, double y, double toX, double toY) {
        final sim = PoolSimulation();
        expect(sim.placeCue(x, y), isTrue);
        final angle = math.atan2(toY - y, toX - x);
        _playOut(sim, ShotCommand(angle: angle, power: 0.12));
        return sim.snapshot().balls.first.pocketed;
      }

      test('take a well-aimed ball', () {
        expect(drops(-6, -1, -10, -5), isTrue, reason: 'corner');
        expect(drops(-6, -4.7, -10, -4.72), isTrue, reason: 'down the rail');
        expect(drops(0, -1, 0, -5), isTrue, reason: 'side');
      });

      test('turn away one that clips a jaw', () {
        expect(drops(-6, -1, -9.1, -5), isFalse, reason: 'corner');
        expect(drops(0, -1, 0.75, -5), isFalse, reason: 'side');
      });

      test('a ball rolling along the rail passes the side pocket', () {
        final sim = PoolSimulation()
          ..placeCue(3, -4.7)
          ..step(const <ShotCommand>[
            ShotCommand(angle: math.pi, power: 0.09),
          ]);
        while (!sim.isAtRest) {
          sim.step();
        }
        final cue = sim.snapshot().balls.first;
        expect(cue.pocketed, isFalse);
        expect(cue.x, lessThan(-1));
      });

      test('nothing ever leaves the table or fails to stop', () {
        final random = math.Random(7);
        final sim = PoolSimulation();
        for (var shot = 0; shot < 25; shot++) {
          _playOut(
            sim,
            ShotCommand(
              angle: random.nextDouble() * 2 * math.pi,
              power: 1,
              side: random.nextDouble() * 2 - 1,
              height: random.nextDouble() * 2 - 1,
            ),
          );
          for (final ball in sim.snapshot().balls) {
            expect(ball.x.abs(), lessThan(PoolTable.halfWidth + 0.6));
            expect(ball.y.abs(), lessThan(PoolTable.halfHeight + 0.6));
          }
          sim.respawnCue();
        }
      });
    });

    test('reports how hard things met, once', () {
      final sim = PoolSimulation()
        ..step(const <ShotCommand>[ShotCommand(angle: 0, power: 0.8)]);
      while (sim.firstBallStruck == null) {
        sim.step();
      }
      expect(sim.takeHits().ball, greaterThan(0.5));
      expect(sim.takeHits(), (ball: 0.0, cushion: 0.0));
    });

    group('spin', () {
      /// Where the cue ball ends up along its line after hitting a lone ball
      /// straight on, measured from where it hit.
      double travelAfterHit(double height) {
        final sim = PoolSimulation();
        // Ball 12 is a back corner of the rack, so it can be driven straight
        // down the table's width with nothing behind it.
        final target = sim.snapshot().balls[12];
        final fromSide = target.y.sign;
        sim
          ..placeCue(target.x + 0.29, 3 * fromSide)
          ..beginShot()
          ..step(<ShotCommand>[
            ShotCommand(
              angle: -math.pi / 2 * fromSide,
              power: 0.15,
              height: height,
            ),
          ]);
        double? hitAt;
        while (!sim.isAtRest) {
          final y = sim.step().balls.first.y;
          if (sim.firstBallStruck != null) hitAt ??= y;
        }
        return (hitAt! - sim.snapshot().balls.first.y) * fromSide;
      }

      test('draw pulls the cue ball back and follow sends it on', () {
        expect(travelAfterHit(-1), lessThan(-0.5));
        expect(travelAfterHit(1), greaterThan(travelAfterHit(-1) + 1));
      });

      double driftOffCushion(double side) {
        final sim = PoolSimulation()..placeCue(-6, 0);
        _playOut(
          sim,
          ShotCommand(angle: math.pi / 2, power: 0.12, side: side),
        );
        return sim.snapshot().balls.first.x + 6;
      }

      test('side spin turns the ball off a cushion', () {
        // Shooting up the table's width, the shooter's right is +x.
        expect(driftOffCushion(1), greaterThan(0.5));
        expect(driftOffCushion(-1), lessThan(-0.5));
        expect(driftOffCushion(0), closeTo(0, 1e-6));
      });
    });

    group('placing balls', () {
      test('accepts a clear spot and refuses every other kind', () {
        final sim = PoolSimulation();
        final before = sim.snapshot();
        final apex = before.balls[1];

        expect(sim.placeCue(apex.x - 0.3, apex.y), isFalse, reason: 'overlap');
        expect(sim.placeCue(-9.9, 0), isFalse, reason: 'inside a cushion');
        expect(sim.placeCue(-9.71, -4.71), isFalse, reason: 'over a pocket');
        expect(
          sim.placeCue(-4, 0, behindHeadString: true),
          isFalse,
          reason: 'in front of the head string',
        );
        expect(sim.placeCue(double.nan, 0), isFalse);
        expect(sim.snapshot(), before);

        expect(sim.placeCue(-7, 2), isTrue);
        expect(sim.snapshot().balls.first.x, -7);
      });

      test('a respawned cue ball never lands on another ball', () {
        // Break hard, repeatedly scratching by hand, over many tables.
        for (var seed = 0; seed < 12; seed++) {
          final sim = PoolSimulation();
          _playOut(sim, ShotCommand(angle: seed * 0.01, power: 1));
          _scratch(sim);
          sim.respawnCue();
          final cue = sim.snapshot().balls.first;
          expect(cue.pocketed, isFalse);
          expect(
            PoolTable.isClear(sim.snapshot(), cue.x, cue.y, ignoring: 0),
            isTrue,
          );
        }
      });
    });
  });
}

/// Shoot [shot] and step until everything stops, returning the steps taken.
int _playOut(PoolSimulation sim, ShotCommand shot) {
  sim.step(<ShotCommand>[shot]);
  var steps = 1;
  while (!sim.isAtRest) {
    sim.step();
    steps++;
    expect(steps, lessThan(60 * 30), reason: 'the table never settled');
  }
  return steps;
}

/// Pot the cue ball by rolling it into a corner from right beside it.
void _scratch(PoolSimulation sim) {
  if (sim.snapshot().balls.first.pocketed) return;
  for (final (x, y) in <(double, double)>[(-9, -4), (-9, 4), (9, 4), (9, -4)]) {
    if (!sim.placeCue(x, y)) continue;
    _playOut(sim, ShotCommand(angle: math.atan2(y.sign, x.sign), power: 0.1));
    if (sim.snapshot().balls.first.pocketed) return;
  }
  fail('no corner was free to scratch into');
}

typedef PoolSnapshotSeq = List<String>;
