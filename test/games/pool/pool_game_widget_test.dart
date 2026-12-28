import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection_transport.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_game.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_game_widget.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_power_control.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_tip_control.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/loopback_peer_connection.dart';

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

  PoolGame gameIn(WidgetTester tester) => tester
      .widget<GameWidget<PoolGame>>(find.byType(GameWidget<PoolGame>))
      .game!;

  testWidgets('only a real pull shoots', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PoolGameWidget()));
    await tester.pump();
    final game = gameIn(tester);
    final bar = tester.getCenter(find.byType(PoolPowerControl));

    Future<void> expectNoShot(String reason) async {
      await tester.pump(const Duration(milliseconds: 200));
      expect(game.isMoving, isFalse, reason: reason);
      expect(game.canShoot, isTrue, reason: reason);
      expect(game.power, 0, reason: reason);
    }

    await tester.dragFrom(bar, const Offset(-25, 0));
    await expectNoShot('a stray touch');

    final cancelled = await tester.startGesture(bar);
    await cancelled.moveBy(const Offset(-200, 0));
    expect(game.power, greaterThan(0));
    await cancelled.moveBy(const Offset(200, 0));
    await cancelled.up();
    await expectNoShot('pushed home again');

    final interrupted = await tester.startGesture(bar);
    await interrupted.moveBy(const Offset(-200, 0));
    await interrupted.cancel();
    await expectNoShot('interrupted by the system');

    await tester.dragFrom(bar, const Offset(-200, 0));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(game.isMoving, isTrue);
  });

  testWidgets('dragging the table aims, tapping points, and neither shoots', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: PoolGameWidget()));
    await tester.pump();
    final game = gameIn(tester);
    final before = game.aim!.angle;

    // Even the first pixel counts, because fine aiming is made of those.
    final finger = await tester.startGesture(
      game.viewport.toScreen(3, 3),
    );
    await finger.moveBy(const Offset(0, -1));
    final nudged = game.aim!.angle;
    expect(nudged, isNot(before));
    expect(nudged, closeTo(before, 0.01));
    await finger.moveBy(const Offset(0, -40));
    await finger.up();
    expect((game.aim!.angle - before).abs(), greaterThan(0.02));

    await tester.tapAt(game.viewport.toScreen(-5, 3));
    expect(game.aim!.angle, closeTo(math.pi / 2, 0.02));
    await tester.pump(const Duration(milliseconds: 200));
    expect(game.isMoving, isFalse);
  });

  testWidgets('the cue ball can be carried before the break', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PoolGameWidget()));
    await tester.pump();
    final game = gameIn(tester);
    final cue = game.snapshot.balls.first;
    await tester.dragFrom(
      game.viewport.toScreen(cue.x, cue.y),
      game.viewport.toScreen(-7, 2) - game.viewport.toScreen(cue.x, cue.y),
    );
    expect(game.snapshot.balls.first.x, closeTo(-7, 0.01));
    expect(game.snapshot.balls.first.y, closeTo(2, 0.01));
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

  testWidgets('holding the tip control shows a large ball beside the finger', (
    tester,
  ) async {
    var tip = Offset.zero;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: StatefulBuilder(
            builder: (context, setState) => PoolTipControl(
              tip: tip,
              onChanged: (value) => setState(() => tip = value),
            ),
          ),
        ),
      ),
    );
    Finder ball(double diameter) => find.byWidgetPredicate(
      (widget) =>
          widget is Container &&
          widget.constraints == BoxConstraints.tight(Size.square(diameter)),
    );
    final control = tester.getRect(find.byType(PoolTipControl));
    expect(ball(PoolTipControl.enlargedDiameter), findsNothing);

    final hold = await tester.startGesture(control.center);
    await tester.pump();
    final large = tester.getRect(ball(PoolTipControl.enlargedDiameter));
    expect(large.bottom, lessThan(control.top));

    // Finer than the small ball, on which this would reach the edge.
    await hold.moveBy(const Offset(20, 0));
    await tester.pump();
    expect(tip.dx, inExclusiveRange(0.2, 0.5));

    await hold.up();
    await tester.pump();
    expect(ball(PoolTipControl.enlargedDiameter), findsNothing);
  });

  testWidgets('draws the cue ball on the cloth from the real pictures', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: PoolGameWidget()));
    final game = tester
        .widget<GameWidget<PoolGame>>(find.byType(GameWidget<PoolGame>))
        .game!;
    // Pictures decode outside the test's own clock.
    for (var i = 0; i < 100 && game.art == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(game.art, isNotNull);

    final recorder = ui.PictureRecorder();
    game.render(Canvas(recorder));
    final picture = recorder.endRecording();
    final size = game.size;
    final pixels = await tester.runAsync(() async {
      final image = await picture.toImage(size.x.round(), size.y.round());
      return image.toByteData();
    });
    Color at(double x, double y) {
      final point = game.viewport.toScreen(x, y);
      final start = (point.dy.round() * size.x.round() + point.dx.round()) * 4;
      return Color.fromARGB(
        255,
        pixels!.getUint8(start),
        pixels.getUint8(start + 1),
        pixels.getUint8(start + 2),
      );
    }

    final cue = game.snapshot.balls.first;
    expect(at(cue.x, cue.y).computeLuminance(), greaterThan(0.5));
    final cloth = HSVColor.fromColor(at(0, 0));
    expect(cloth.hue, inInclusiveRange(180, 230), reason: 'blue cloth');
  });

  testWidgets('leaving a live match asks first', (tester) async {
    final (connection, _) = LoopbackPeerConnection.pair();
    final transport = PeerConnectionTransport(
      connection: connection,
      localPeerId: 'host-1',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PoolGameWidget(
                  session: GameSession(
                    transport: transport,
                    role: PeerRole.host,
                    localPlayerId: 'host-1',
                    remotePlayerName: 'Sam',
                  ),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    await tester.tap(find.text('open'));
    await settle();
    await tester.tap(find.byTooltip('Leave game'));
    await settle();
    await tester.tap(find.text('Keep Playing'));
    await settle();
    expect(find.byType(PoolGameWidget), findsOneWidget);

    await tester.tap(find.byTooltip('Leave game'));
    await settle();
    expect(find.text('It ends for Sam too.'), findsOneWidget);
    await tester.tap(find.text('Leave'));
    await settle();
    expect(find.byType(PoolGameWidget), findsNothing);
    unawaited(transport.disconnect());
    await tester.pump(const Duration(seconds: 5));
  });
}
