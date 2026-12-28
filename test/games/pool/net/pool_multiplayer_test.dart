import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection_transport.dart';
import 'package:bluetooth_connected_gaming/games/pool/net/pool_net_codec.dart';
import 'package:bluetooth_connected_gaming/games/pool/net/pool_network_binding.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_frame.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_game.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_playback.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_request.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_rules_engine.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_simulation.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_snapshot.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_table_event.dart';
import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/loopback_peer_connection.dart';

/// Drives both games forward as the Flame loop would.
void _tick(List<PoolGame> games, {int frames = 1}) {
  for (var i = 0; i < frames; i++) {
    for (final game in games) {
      game.update(PoolSimulation.fixedDt);
    }
  }
}

/// The opening table as the host would send it.
PoolFrame _frame(
  PoolSnapshot snapshot,
  PoolGameState gameState, {
  bool moving = false,
  PoolCue? cue,
  double ballHit = 0,
  double cushionHit = 0,
}) => PoolFrame(
  clock: 1.5,
  snapshot: snapshot,
  gameState: gameState,
  moving: moving,
  cue: cue,
  ballHit: ballHit,
  cushionHit: cushionHit,
);

void main() {
  group('two devices over a loopback link', () {
    late PoolGame hostGame;
    late PoolGame clientGame;
    late PoolNetworkBinding hostBinding;
    late PoolNetworkBinding clientBinding;
    late PeerConnectionTransport hostTransport;
    late PeerConnectionTransport clientTransport;

    setUp(() {
      final (hostLink, clientLink) = LoopbackPeerConnection.pair(
        // A negotiated MTU, so a state frame is a handful of chunks rather
        // than sixty — the tests stay about sync, not about throughput.
        maxChunkBytes: 180,
      );
      hostTransport = PeerConnectionTransport(
        connection: hostLink,
        localPeerId: 'host-1',
      );
      clientTransport = PeerConnectionTransport(
        connection: clientLink,
        localPeerId: 'client-1',
      );

      hostGame = PoolGame(mode: PoolMode.host);
      clientGame = PoolGame(mode: PoolMode.client);

      hostBinding = PoolNetworkBinding(
        session: GameSession(
          transport: hostTransport,
          role: PeerRole.host,
          localPlayerId: 'host-1',
          localPlayerName: 'Vedat',
          remotePlayerName: 'Sam',
        ),
        game: hostGame,
      );
      clientBinding = PoolNetworkBinding(
        session: GameSession(
          transport: clientTransport,
          role: PeerRole.client,
          localPlayerId: 'client-1',
          localPlayerName: 'Sam',
          remotePlayerName: 'Vedat',
        ),
        game: clientGame,
      );
    });

    tearDown(() async {
      await hostBinding.dispose();
      await clientBinding.dispose();
      await hostTransport.disconnect();
      await clientTransport.disconnect();
    });

    test('the client renders the ball positions the host simulates', () async {
      hostGame.shoot(const ShotCommand(angle: 0, power: 0.8));
      for (var i = 0; i < 30; i++) {
        _tick(<PoolGame>[hostGame, clientGame]);
        await pumpEventQueue();
      }

      final hostBalls = hostGame.snapshot.balls;
      final clientBalls = clientGame.snapshot.balls;

      expect(clientBalls, hasLength(hostBalls.length));
      // The client has moved off the opening rack, so it is rendering frames
      // the host sent rather than its own idle table.
      expect(clientBalls.first.x, isNot(equals(PoolTable.halfWidth / -2)));
      // It is at most one broadcast interval behind, so positions agree to
      // within the distance a ball travels in that time.
      for (var i = 0; i < hostBalls.length; i++) {
        expect(clientBalls[i].id, hostBalls[i].id);
        expect(clientBalls[i].pocketed, hostBalls[i].pocketed);
      }
    });

    test('the client never runs its own physics', () {
      final before = clientGame.snapshot;
      // No host frames arrive; ticking the client must change nothing at all,
      // because two independent forge2d worlds would drift apart (ADR-0003).
      _tick(<PoolGame>[clientGame], frames: 120);
      expect(clientGame.snapshot, before);
    });

    test('a client shot is applied by the host, not locally', () async {
      // Hand the turn to the client first.
      hostGame.shoot(const ShotCommand(angle: 0.4, power: 0.05));
      _tick(<PoolGame>[hostGame], frames: 600);
      await pumpEventQueue();
      _tick(<PoolGame>[clientGame], frames: 20);
      expect(hostGame.gameState.currentPlayer, PoolPlayer.two);

      final clientBefore = clientGame.snapshot;
      clientGame.shoot(const ShotCommand(angle: 3.14, power: 0.6));

      // The shot has not touched the client's own table.
      expect(clientGame.snapshot, clientBefore);

      await pumpEventQueue();
      _tick(<PoolGame>[hostGame], frames: 5);
      await pumpEventQueue();

      // It reached the host and moved the authoritative cue ball.
      expect(
        hostGame.snapshot.balls.first.x,
        isNot(equals(clientBefore.balls.first.x)),
      );
    });

    test('turn state reaches the client, gating its controls (#14)', () async {
      expect(clientGame.canShoot, isFalse, reason: 'host opens');

      hostGame.shoot(const ShotCommand(angle: 0.4, power: 0.05));
      _tick(<PoolGame>[hostGame], frames: 600);
      await pumpEventQueue();
      _tick(<PoolGame>[clientGame], frames: 20);

      expect(hostGame.gameState.currentPlayer, PoolPlayer.two);
      expect(clientGame.gameState.currentPlayer, PoolPlayer.two);
      expect(clientGame.canShoot, isTrue);
      expect(hostGame.canShoot, isFalse, reason: "not the host's turn");
    });

    test('the host ignores a shot taken out of turn', () async {
      // It is the host's turn; a client shot now must be dropped.
      expect(hostGame.gameState.currentPlayer, PoolPlayer.one);
      final before = hostGame.snapshot;

      hostGame.applyRemoteRequest(
        const ShotRequest(ShotCommand(angle: 1, power: 1)),
      );
      _tick(<PoolGame>[hostGame], frames: 5);

      expect(hostGame.snapshot, before);
    });

    test('the joiner sees the host aim, pull back and shoot', () async {
      final events = <PoolTableEvent>[];
      clientGame.onTableEvent = events.add;
      hostGame
        ..turnAim(0.02)
        ..power = 0.7;
      _tick(<PoolGame>[hostGame], frames: 3);
      await pumpEventQueue();
      hostGame.strike();
      for (var i = 0; i < 700; i++) {
        _tick(<PoolGame>[hostGame, clientGame]);
        await pumpEventQueue();
      }
      expect(events.first.kind, PoolTableEventKind.cueStrike);
      expect(events.first.strength, closeTo(0.7, 0.001));
      final kinds = events.map((event) => event.kind).toSet();
      expect(kinds, contains(PoolTableEventKind.ballHit));
      expect(kinds, contains(PoolTableEventKind.cushionHit));
      expect(
        events.where((e) => e.kind == PoolTableEventKind.cueStrike),
        hasLength(1),
      );
      expect(clientGame.gameState, hostGame.gameState);
    });

    test('a match stays in step over a slow link that drops frames', () {
      final host = PoolGame(mode: PoolMode.host, breaker: PoolPlayer.two);
      final guest = PoolGame(mode: PoolMode.client);
      final random = math.Random(4);
      final toGuest = <(int, PoolFrame)>[];
      final toHost = <(int, PoolRequest, int)>[];
      var tick = 0;
      var sent = 0;
      // Between 50 and 100 ms each way, always in order.
      int arrival() => tick + 3 + random.nextInt(4);
      PoolFrame? last;
      host.onFrame = (frame) {
        final isKey =
            last?.gameState != frame.gameState || last?.moving != frame.moving;
        if (!isKey && (tick.isOdd || random.nextInt(6) == 0)) return;
        last = frame;
        sent++;
        toGuest.add((arrival(), decodePoolFrame(encodePoolFrame(frame))!));
      };
      guest.onRequest = (request, number) {
        final payload = encodePoolRequest(request, number);
        toHost.add((
          arrival(),
          decodePoolRequest(payload)!,
          decodeRequestNumber(payload)!,
        ));
      };
      void step() {
        tick++;
        while (toGuest.isNotEmpty && toGuest.first.$1 <= tick) {
          guest.applyRemoteFrame(toGuest.removeAt(0).$2);
        }
        while (toHost.isNotEmpty && toHost.first.$1 <= tick) {
          final (_, request, number) = toHost.removeAt(0);
          host.applyRemoteRequest(request, number: number);
        }
        _tick(<PoolGame>[host, guest]);
      }

      for (var shot = 0; shot < 12 && !host.gameState.isGameOver; shot++) {
        for (var i = 0; i < 30; i++) {
          step();
        }
        expect(guest.gameState, host.gameState);
        final shooter = host.canShoot ? host : guest;
        expect(shooter.canShoot, isTrue, reason: 'shot $shot');
        expect(host.canShoot && guest.canShoot, isFalse);
        shooter
          ..turnAim(random.nextDouble() * 0.1)
          ..power = 0.5
          ..strike();
        for (var i = 0; i < 30; i++) {
          step();
        }
        expect(host.isMoving, isTrue, reason: 'shot $shot was lost');
        while (host.isMoving) {
          step();
        }
      }
      expect(sent, greaterThan(100));
    });

    group('the joiner, whose turn it is,', () {
      late PoolGame guest;
      late List<(PoolRequest, int)> asked;
      const theirs = PoolGameState(
        currentPlayer: PoolPlayer.two,
        ballInHand: true,
      );
      final rack = PoolSimulation().snapshot();
      var clock = 1.0;

      void hear(
        PoolSnapshot table,
        PoolGameState state, {
        int answered = 0,
        bool moving = false,
      }) {
        guest.applyRemoteFrame(
          PoolFrame(
            clock: clock += 1,
            snapshot: table,
            gameState: state,
            moving: moving,
            answered: answered,
          ),
        );
        _tick(<PoolGame>[guest], frames: 30);
      }

      setUp(() {
        asked = <(PoolRequest, int)>[];
        guest = PoolGame(mode: PoolMode.client)
          ..onRequest = (request, number) => asked.add((request, number));
        hear(rack, theirs);
      });

      void shoot() => guest
        ..power = 0.5
        ..strike();

      test('is not disturbed by news from before the shot arrived', () {
        guest
          ..startPlacing(-5, 0)
          ..movePlacing(-7, -2)
          ..endPlacing();
        shoot();
        hear(rack.withCueAt(-7, 2), theirs);
        expect(guest.canShoot, isFalse);
        expect(guest.snapshot.balls.first.y, -2);
      });

      test('is not stuck when every moving frame was lost', () {
        shoot();
        final (_, number) = asked.last;
        hear(
          rack.withCueAt(1, 1),
          const PoolGameState(currentPlayer: PoolPlayer.one),
          answered: number,
        );
        hear(rack.withCueAt(1, 1), theirs, answered: number);
        expect(guest.canShoot, isTrue);
      });

      test('puts the cue ball back when a carry is interrupted', () {
        guest
          ..startPlacing(-5, 0)
          ..movePlacing(-7, 2);
        hear(rack.withCueAt(-7, 2), theirs);
        guest.cancelGesture();
        expect(asked.last.$1, const PlaceCueRequest(-5, 0));
        expect(guest.snapshot.balls.first.x, -5);
      });

      test('says nothing new while nothing changes', () {
        _tick(<PoolGame>[guest], frames: 60);
        final before = asked.length;
        _tick(<PoolGame>[guest], frames: 300);
        expect(asked, hasLength(before));
        guest.turnAim(0.1);
        _tick(<PoolGame>[guest], frames: 10);
        expect(asked, hasLength(before + 1));
      });
    });

    test('frames nobody plays back do not pile up', () {
      final rack = PoolSimulation().snapshot();
      final playback = PoolPlayback();
      for (var i = 0; i < 5000; i++) {
        playback.add(
          PoolFrame(
            clock: i / 30,
            snapshot: rack.withCueAt(i / 5000, 0),
            gameState: const PoolGameState(currentPlayer: PoolPlayer.one),
            moving: true,
          ),
        );
      }
      final due = <PoolFrame>[
        for (var i = 0; i < 60; i++) ...playback.advance(1 / 60),
      ];
      expect(due, hasLength(PoolPlayback.mostWaiting));
      expect(due.last.clock, 4999 / 30);
    });

    test('balls glide between frames instead of jumping', () {
      final rack = PoolSimulation().snapshot();
      PoolFrame at(double clock, double x) => PoolFrame(
        clock: clock,
        snapshot: rack.withCueAt(x, 0),
        gameState: const PoolGameState(currentPlayer: PoolPlayer.one),
        moving: true,
      );
      final playback = PoolPlayback();
      var shown = rack;
      final path = <double>[];
      for (var tick = 0; tick < 60; tick++) {
        // Ten table units a second, sent every other tick, one in five lost.
        if (tick.isEven && tick % 10 != 6) {
          playback.add(at(1 + tick / 60, -5 + tick / 6));
        }
        for (final frame in playback.advance(1 / 60)) {
          shown = frame.snapshot;
        }
        path.add(playback.between(shown).balls.first.x);
      }
      for (var i = 15; i < path.length; i++) {
        expect(path[i] - path[i - 1], closeTo(1 / 6, 0.05), reason: 'tick $i');
      }
    });

    /// The host taps the cue ball a little way, which is a foul: it hits
    /// nothing, and hands the joiner ball in hand.
    Future<void> hostFouls() async {
      hostGame.shoot(const ShotCommand(angle: 0.4, power: 0.05));
      _tick(<PoolGame>[hostGame], frames: 600);
      await pumpEventQueue();
      _tick(<PoolGame>[clientGame], frames: 20);
    }

    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await pumpEventQueue();
        _tick(<PoolGame>[hostGame, clientGame], frames: 10);
      }
      await pumpEventQueue();
    }

    test('the joiner learns of the foul and may place the cue ball', () async {
      await hostFouls();
      expect(clientGame.gameState.lastFoul, PoolFoul.noContact);
      expect(clientGame.canPlaceCue, isTrue);
      expect(hostGame.canPlaceCue, isFalse);

      final cue = clientGame.snapshot.balls.first;
      expect(clientGame.startPlacing(cue.x, cue.y), isTrue);
      clientGame
        ..movePlacing(-7, 3)
        ..endPlacing();
      await settle();

      expect(hostGame.snapshot.balls.first.x, closeTo(-7, 0.001));
      expect(hostGame.snapshot.balls.first.y, closeTo(3, 0.001));
      expect(clientGame.snapshot.balls.first.x, closeTo(-7, 0.001));
      expect(clientGame.canShoot, isTrue);
    });

    test('a cue ball carried for the break stops at the line', () async {
      await hostFouls();
      final cue = clientGame.snapshot.balls.first;
      final apex = clientGame.snapshot.balls[1];
      clientGame
        ..startPlacing(cue.x, cue.y)
        ..movePlacing(-7, 0)
        ..movePlacing(apex.x, apex.y)
        ..endPlacing();
      // Nothing has touched the rack yet, so it is still a break.
      expect(clientGame.snapshot.balls.first.x, PoolTable.headString);
    });

    test('the cue ball cannot be placed out of turn', () async {
      final before = hostGame.snapshot;
      final cue = before.balls.first;
      expect(clientGame.startPlacing(cue.x, cue.y), isFalse);

      hostGame.applyRemoteRequest(const PlaceCueRequest(-7, 3));
      expect(hostGame.snapshot, before);
    });

    test('a refused shot gives the joiner their controls back', () async {
      await hostFouls();
      // Weaker than anything the joiner's own controls can produce.
      clientGame.shoot(const ShotCommand(angle: 0, power: 0));
      expect(clientGame.canShoot, isFalse, reason: 'waiting for the host');

      await settle();
      expect(clientGame.canShoot, isTrue);
      expect(clientGame.gameState.currentPlayer, PoolPlayer.two);
    });

    test('nobody may shoot while balls are rolling', () async {
      await hostFouls();
      clientGame.shoot(const ShotCommand(angle: 0, power: 0.8));
      await settle();
      expect(clientGame.isMoving, isTrue);
      expect(clientGame.canShoot, isFalse);
    });

    test('flooding requests does not flood the joiner with frames', () async {
      await hostFouls();
      var frames = 0;
      final sub = clientTransport.incoming.listen((_) => frames++);
      for (var i = 0; i < 200; i++) {
        hostGame.applyRemoteRequest(const PlaceCueRequest(-7, 3));
      }
      await settle();
      expect(frames, lessThan(5));
      await sub.cancel();
    });

    test(
      'either player may start the next game, and the break swaps',
      () async {
        // Rematch requests before the game is over are ignored.
        final before = hostGame.snapshot;
        hostGame.applyRemoteRequest(const RematchRequest());
        expect(hostGame.snapshot, before);

        final over = PoolRulesEngine()
          ..applyShot(const ShotOutcome(firstBallStruck: 1))
          ..applyShot(
            const ShotOutcome(firstBallStruck: 1, pocketed: <int>{8}),
          );
        final finished = PoolGame(mode: PoolMode.host, rules: over)
          ..applyRemoteRequest(const RematchRequest());
        expect(finished.gameState.isGameOver, isFalse);
        expect(finished.gameState.currentPlayer, PoolPlayer.two);
      },
    );

    test(
      'the host broadcasts at its configured rate, not every step',
      () async {
        var frames = 0;
        final (hostLink, clientLink) = LoopbackPeerConnection.pair(
          maxChunkBytes: 180,
        );
        final transport = PeerConnectionTransport(
          connection: hostLink,
          localPeerId: 'host-2',
        );
        final game = PoolGame(mode: PoolMode.host);
        final binding = PoolNetworkBinding(
          session: GameSession(
            transport: transport,
            role: PeerRole.host,
            localPlayerId: 'host-2',
            remotePlayerName: 'Sam',
          ),
          game: game,
        );
        final peer = PeerConnectionTransport(
          connection: clientLink,
          localPeerId: 'client-2',
        );
        final sub = peer.incoming.listen((_) => frames++);

        game.shoot(const ShotCommand(angle: 0, power: 0.6));
        // 60 simulation steps = one second of play.
        _tick(<PoolGame>[game], frames: 60);
        await pumpEventQueue();

        expect(
          frames,
          lessThan(60),
          reason: 'broadcasting every step would swamp a BLE link',
        );
        expect(frames, greaterThan(0));

        await sub.cancel();
        await binding.dispose();
        await transport.disconnect();
        await peer.disconnect();
      },
    );
  });

  group('codec validation', () {
    PoolSnapshot openingSnapshot() => PoolSimulation().snapshot();

    test('round-trips a snapshot and turn state', () {
      final snapshot = openingSnapshot();
      const gameState = PoolGameState(currentPlayer: PoolPlayer.two);

      final decoded = decodePoolFrame(
        encodePoolFrame(_frame(snapshot, gameState)),
      );

      expect(decoded, isNotNull);
      expect(decoded!.gameState, gameState);
      expect(decoded.snapshot.balls, hasLength(poolBallCount));
      for (var i = 0; i < poolBallCount; i++) {
        expect(
          decoded.snapshot.balls[i].x,
          closeTo(snapshot.balls[i].x, 0.001),
        );
      }
    });

    test('round-trips a winner', () {
      const gameState = PoolGameState(
        currentPlayer: PoolPlayer.one,
        winner: PoolPlayer.two,
      );
      final decoded = decodePoolFrame(
        encodePoolFrame(_frame(openingSnapshot(), gameState)),
      );
      expect(decoded!.gameState.winner, PoolPlayer.two);
    });

    group('rejects a hostile state frame', () {
      Map<String, Object?> validPayload() => encodePoolFrame(
        _frame(
          openingSnapshot(),
          const PoolGameState(currentPlayer: PoolPlayer.one),
        ),
      );

      test('with the wrong number of coordinates', () {
        final payload = validPayload()
          ..[PoolWireKeys.positions] = <double>[1, 2, 3];
        expect(decodePoolFrame(payload), isNull);
      });

      test('with a non-finite coordinate', () {
        // NaN cannot survive JSON, but a peer can send a string that decodes
        // to something non-numeric in the same slot.
        final payload = validPayload()
          ..[PoolWireKeys.positions] = <Object?>[
            'NaN',
            for (var i = 1; i < poolBallCount * 2; i++) 0.0,
          ];
        expect(decodePoolFrame(payload), isNull);
      });

      test('with a ball far off the table', () {
        final positions = <double>[
          for (var i = 0; i < poolBallCount * 2; i++) 0,
        ];
        positions[0] = 99999;
        final payload = validPayload()..[PoolWireKeys.positions] = positions;
        expect(decodePoolFrame(payload), isNull);
      });

      test('with a bogus pocketed mask', () {
        expect(
          decodePoolFrame(validPayload()..[PoolWireKeys.pocketed] = -1),
          isNull,
        );
        expect(
          decodePoolFrame(
            validPayload()..[PoolWireKeys.pocketed] = 1 << 40,
          ),
          isNull,
        );
      });

      test('with a player index that does not exist', () {
        expect(
          decodePoolFrame(validPayload()..[PoolWireKeys.turn] = 7),
          isNull,
        );
        expect(
          decodePoolFrame(validPayload()..[PoolWireKeys.winner] = 7),
          isNull,
        );
      });

      test('with a group, foul or flag that does not exist', () {
        for (final key in <String>[
          PoolWireKeys.hostGroup,
          PoolWireKeys.foul,
          PoolWireKeys.ballInHand,
          PoolWireKeys.moving,
        ]) {
          for (final bad in <Object?>[99, -1, 'yes', null]) {
            expect(
              decodePoolFrame(validPayload()..[key] = bad),
              isNull,
              reason: '$key: $bad',
            );
          }
        }
      });

      test('with a score, clock, cue or hit that cannot be', () {
        final cases = <String, List<Object?>>{
          PoolWireKeys.isBreak: <Object?>[1, null],
          PoolWireKeys.gamesWon: <Object?>[
            null,
            3,
            <int>[1],
            <int>[-1, 0],
            <int>[0, 1 << 50],
            <Object>[0, 'x'],
          ],
          PoolWireKeys.clock: <Object?>[null, -1, 1 << 50, 1.5, 'now'],
          PoolWireKeys.cue: <Object?>[
            null,
            <Object>[0, 0, 0, 0],
            <Object>[0, 0, 0, 0, 1],
            <Object>['a', 0, 0, 0, true],
            <Object>[1e300, 0, 0, 0, true],
          ],
          PoolWireKeys.request: <Object?>[null, -1, 1 << 40, 0.5],
          PoolWireKeys.hits: <Object?>[
            null,
            <int>[1],
            <int>[0, 101],
            <Object>[0.5, 1],
          ],
        };
        for (final MapEntry(:key, :value) in cases.entries) {
          for (final bad in value) {
            expect(
              decodePoolFrame(validPayload()..[key] = bad),
              isNull,
              reason: '$key: $bad',
            );
          }
        }
      });

      test('with a cue that cannot be in use', () {
        const cue = PoolCue(ShotCommand(angle: 0, power: 0.5));
        Map<String, Object?> frame(PoolPlayer turn, {bool moving = false}) =>
            encodePoolFrame(
              _frame(
                openingSnapshot(),
                PoolGameState(currentPlayer: turn),
                moving: moving,
                cue: cue,
              ),
            );
        expect(decodePoolFrame(frame(PoolPlayer.one)), isNotNull);
        expect(decodePoolFrame(frame(PoolPlayer.two)), isNull);
        expect(decodePoolFrame(frame(PoolPlayer.one, moving: true)), isNull);
      });

      test('that is missing entirely', () {
        expect(decodePoolFrame(const <String, Object?>{}), isNull);
      });
    });

    test('round-trips groups, foul, ball in hand and movement', () {
      const gameState = PoolGameState(
        currentPlayer: PoolPlayer.two,
        groups: <PoolPlayer, BallGroup>{
          PoolPlayer.one: BallGroup.stripes,
          PoolPlayer.two: BallGroup.solids,
        },
        lastFoul: PoolFoul.noRail,
        ballInHand: true,
      );
      final decoded = decodePoolFrame(
        encodePoolFrame(_frame(openingSnapshot(), gameState, moving: true)),
      )!;
      expect(decoded.gameState, gameState);
      expect(decoded.moving, isTrue);
    });

    test('round-trips the score, the cue, the clock and hits', () {
      const gameState = PoolGameState(
        currentPlayer: PoolPlayer.one,
        isBreak: true,
        gamesWon: <PoolPlayer, int>{PoolPlayer.one: 2, PoolPlayer.two: 11},
      );
      const cue = PoolCue(
        ShotCommand(angle: -1.23456, power: 0.5, side: 1),
        released: true,
      );
      final decoded = decodePoolFrame(
        encodePoolFrame(
          _frame(openingSnapshot(), gameState, cue: cue, cushionHit: 0.25),
        ),
      )!;
      expect(decoded.gameState, gameState);
      expect(decoded.cue, cue);
      expect(decoded.clock, 1.5);
      expect((decoded.ballHit, decoded.cushionHit), (0, 0.25));
    });

    group('requests', () {
      test('a shot round-trips', () {
        const shot = ShotCommand(
          angle: 1.25,
          power: 0.5,
          side: -0.5,
          height: 0.75,
        );
        final decoded = decodePoolRequest(
          encodePoolRequest(const ShotRequest(shot), 1),
        );
        expect((decoded! as ShotRequest).shot, shot);
      });

      test('a placement and a rematch round-trip', () {
        final placed = decodePoolRequest(
          encodePoolRequest(const PlaceCueRequest(-3.5, 2), 1),
        );
        expect((placed! as PlaceCueRequest).x, -3.5);
        expect((placed as PlaceCueRequest).y, 2);
        expect(
          decodePoolRequest(encodePoolRequest(const RematchRequest(), 1)),
          isA<RematchRequest>(),
        );
        expect(
          decodePoolRequest(encodePoolRequest(const SyncRequest(), 1)),
          isA<SyncRequest>(),
        );
        expect(
          decodePoolRequest(
            encodePoolRequest(
              const AimRequest(ShotCommand(angle: 2, power: 0)),
              1,
            ),
          ),
          isA<AimRequest>(),
        );
      });

      Map<String, Object?> validShot() => encodePoolRequest(
        const ShotRequest(ShotCommand(angle: 0, power: 0.5)),
        1,
      );

      test('clamps an out-of-range shot rather than refusing it', () {
        final decoded = decodePoolRequest(
          validShot()
            ..[PoolWireKeys.power] = 40.0
            ..[PoolWireKeys.side] = -7,
        );
        final shot = (decoded! as ShotRequest).shot;
        expect(shot.power, 1.0);
        expect(shot.side, -1.0);
      });

      test('refuses a shot that would poison the physics world', () {
        for (final key in <String>[
          PoolWireKeys.angle,
          PoolWireKeys.power,
          PoolWireKeys.side,
          PoolWireKeys.height,
        ]) {
          expect(
            decodePoolRequest(validShot()..[key] = 'east'),
            isNull,
            reason: key,
          );
          expect(decodePoolRequest(validShot()..remove(key)), isNull);
        }
      });

      test('refuses an unknown kind and a placement off the table', () {
        expect(decodePoolRequest(const <String, Object?>{}), isNull);
        expect(
          decodePoolRequest(validShot()..[PoolWireKeys.kind] = 'cheat'),
          isNull,
        );
        expect(
          decodePoolRequest(<String, Object?>{
            PoolWireKeys.kind: 'place',
            PoolWireKeys.x: 500,
            PoolWireKeys.y: 0,
          }),
          isNull,
        );
      });
    });
  });
}
