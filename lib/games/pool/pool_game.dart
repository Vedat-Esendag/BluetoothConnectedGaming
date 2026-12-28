import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/games/pool/pool_art.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_ball_motion.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_painter.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_request.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_rules_engine.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_simulation.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_snapshot.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_viewport.dart';
import 'package:bluetooth_connected_gaming/games/pool/shot_command.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';

/// Which side of a match this device is playing (ADR-0003).
enum PoolMode {
  /// One device, two players taking turns. This device simulates.
  local,

  /// Two devices; this one runs the authoritative simulation and broadcasts it.
  host,

  /// Two devices; this one renders what the host sends and sends shots back.
  /// It never steps physics — that is what keeps the two devices identical
  /// rather than merely similar.
  client,
}

/// The Flame render/loop layer for Pool.
///
/// Owns a [PoolSimulation] and a [PoolRulesEngine] and drives them at a fixed
/// timestep. Local play and hosting are the same code path; a **client** is the
/// exception — it steps nothing and simply renders the snapshots the host
/// sends, because two independent forge2d worlds would diverge on
/// floating-point rounding within a few seconds (ADR-0003, ADR-0008).
///
/// It knows nothing about the transport: a host publishes snapshots through
/// [onAuthoritativeState] and a client asks for things through [onRequest]. `PoolNetworkBinding` is what connects those to a
/// `GameSession`.
class PoolGame extends FlameGame {
  PoolGame({
    PoolSimulation? simulation,
    PoolRulesEngine? rules,
    this.mode = PoolMode.local,
  }) : _sim = simulation ?? PoolSimulation(),
       _rules = rules ?? PoolRulesEngine();

  /// Cap on physics catch-up per frame, so a long pause (e.g. backgrounding)
  /// doesn't trigger a huge burst of steps in a single update.
  static const int _maxCatchUpSteps = 8;

  /// How long the cue takes to swing through once released, in seconds.
  static const double _strikeDuration = 0.07;

  /// How soon after a remote request the client is sent the result, in seconds.
  /// Batching them caps what a peer that floods requests can make us send.
  static const double _resyncDelay = 0.1;

  /// Whether this device simulates, or renders what it is told.
  final PoolMode mode;

  /// Called on the host after every simulation step with the authoritative
  /// state to broadcast. Null for a local or client game.
  ValueChanged<PoolSnapshot>? onAuthoritativeState;

  /// Called on a client when the player does something, so it can be sent to the
  /// host instead of decided locally. Null for a local or host game.
  ValueChanged<PoolRequest>? onRequest;

  /// Called on the host just before it publishes a state that did not follow
  /// from the last one by simulation, such as a new game or a placed cue ball,
  /// so that the frame is sent even if the rules state is unchanged.
  VoidCallback? onDiscontinuity;

  PoolSimulation _sim;
  PoolRulesEngine _rules;

  /// The current rules/turn state, for the HUD to observe.
  final ValueNotifier<PoolGameState> stateNotifier = ValueNotifier(
    const PoolGameState(currentPlayer: PoolPlayer.one),
  );

  /// The latest snapshot, refreshed as the sim steps and read by the renderer —
  /// avoids allocating a new snapshot every render frame.
  late PoolSnapshot _lastSnapshot = _sim.snapshot();

  final PoolBallMotion _motion = PoolBallMotion();

  double _accumulator = 0;
  ShotCommand? _pendingShot;
  bool _settling = false;
  PoolPlayer _breaker = PoolPlayer.one;
  double? _resyncIn;

  ShotCommand? _aim;
  bool _striking = false;
  double _strikeProgress = 0;
  (double, double)? _placing;
  Set<int> _pocketedBeforeShot = const <int>{};

  /// The seat this device plays. The host is Player 1 (#13); in local play the
  /// one device plays both seats.
  PoolPlayer get localSeat =>
      mode == PoolMode.client ? PoolPlayer.two : PoolPlayer.one;

  /// Whether the local player may shoot right now: the table is at rest, the
  /// game is ongoing, and — in a two-device match — it is this player's turn.
  bool get canShoot {
    final state = gameState;
    if (_settling || _striking || state.isGameOver) return false;
    if (mode == PoolMode.local) return true;
    return state.currentPlayer == localSeat;
  }

  /// Whether balls are still rolling.
  bool get isMoving => _settling;

  /// Whether the local player may move the cue ball before shooting.
  bool get canPlaceCue => canShoot && gameState.ballInHand;

  /// The shot being lined up, or null when none is. Drawn, never simulated.
  ShotCommand? get aim => _aim;

  /// Ignored once the cue is swinging: a released shot cannot be taken back.
  set aim(ShotCommand? shot) {
    if (!_striking) _aim = canShoot ? shot : null;
  }

  /// The pictures to draw with. Until they have loaded only the floor shows.
  PoolArt? art;

  /// The edges of the screen that belong to controls rather than the table.
  EdgeInsets insets = EdgeInsets.zero;

  /// How the table sits on this screen.
  PoolViewport get viewport =>
      PoolViewport(Size(size.x, size.y), insets: insets);

  /// The current authoritative snapshot, for the host to broadcast.
  PoolSnapshot get snapshot => _lastSnapshot;

  /// The current rules state.
  ///
  /// A client has a rules engine but never advances it — the authority is the
  /// host (ADR-0003) — so its turn and winner come from the last state frame
  /// received, which is what [stateNotifier] holds.
  PoolGameState get gameState =>
      mode == PoolMode.client ? stateNotifier.value : _rules.state;

  /// Swing the cue at the current [aim], shooting when it lands. Does nothing
  /// if no shot is lined up.
  void strike() {
    if (_aim == null || !canShoot) return;
    _striking = true;
    _strikeProgress = 0;
  }

  /// Take a shot as the local player.
  ///
  /// On a client this does not touch the simulation — the shot is handed to
  /// [onRequest] and only becomes real when the host's next state frame says
  /// so. Ignored while the table is settling, the game is over, or it is the
  /// other player's turn.
  void shoot(ShotCommand command) {
    if (!canShoot) return;
    if (mode == PoolMode.client) {
      // Hold further shots until the host answers. It always does: with the
      // rolling table, or with the unchanged one if it refuses.
      _settling = true;
      onRequest?.call(ShotRequest(command));
      return;
    }
    _applyShot(command);
  }

  /// Pick up the cue ball if ([x], [y]) is on it and the player may move it.
  bool startPlacing(double x, double y) {
    const reach = PoolTable.ballRadius * 3;
    final cue = _lastSnapshot.balls.first;
    final isOnCue =
        math.pow(x - cue.x, 2) + math.pow(y - cue.y, 2) <= reach * reach;
    if (!canPlaceCue || !isOnCue) return false;
    _placing = (cue.x, cue.y);
    return true;
  }

  /// Carry the cue ball to ([x], [y]). Where it cannot rest, it stays at the
  /// last spot where it could.
  void movePlacing(double x, double y) {
    if (_placing == null) return;
    if (PoolTable.isClear(
      _lastSnapshot,
      x,
      y,
      ignoring: PoolRulesEngine.cueBall,
    )) {
      _placing = (x, y);
    }
  }

  /// Forget any aim or carried cue ball, leaving the table as it was.
  void cancelGesture() {
    aim = null;
    _placing = null;
  }

  /// Put the cue ball down where it was carried.
  void endPlacing() {
    final spot = _placing;
    _placing = null;
    if (spot == null || !canPlaceCue) return;
    final (x, y) = spot;
    if (mode == PoolMode.client) {
      // Shown at once so the ball does not jump back while the host answers.
      _lastSnapshot = _lastSnapshot.withCueAt(x, y);
      onRequest?.call(PlaceCueRequest(x, y));
      return;
    }
    if (!_sim.placeCue(x, y)) return;
    _lastSnapshot = _sim.snapshot();
    _publishJump();
  }

  /// Start the next game. Either player may ask once this one is over.
  void rematch() {
    if (mode == PoolMode.client) {
      onRequest?.call(const RematchRequest());
    } else {
      resetGame();
    }
  }

  /// Act on something the client asked for. Host only.
  ///
  /// The host is the authority (ADR-0003), so everything is re-checked here
  /// rather than trusting that the client asked at a legal moment: a client
  /// that shoots out of turn — buggy or hostile — changes nothing, and is
  /// simply sent the true state again.
  void applyRemoteRequest(PoolRequest request) {
    if (mode != PoolMode.host) return;
    final state = _rules.state;
    final isTheirTurn =
        !_settling &&
        !state.isGameOver &&
        state.currentPlayer == PoolPlayer.two;
    switch (request) {
      case ShotRequest(:final shot)
          when isTheirTurn && shot.power >= ShotCommand.minPower:
        _applyShot(shot);
      case RematchRequest() when state.isGameOver:
        resetGame();
      case PlaceCueRequest(:final x, :final y)
          when isTheirTurn && state.ballInHand && _sim.placeCue(x, y):
        _lastSnapshot = _sim.snapshot();
        _resyncIn ??= _resyncDelay;
      default:
        _resyncIn ??= _resyncDelay;
    }
  }

  /// Adopt the host's authoritative state. Client only.
  void applyRemoteState(
    PoolSnapshot snapshot,
    PoolGameState gameState, {
    required bool moving,
  }) {
    if (mode != PoolMode.client) return;
    _lastSnapshot = snapshot;
    // The host owns "is the table still moving": a client that guessed would
    // re-enable its own controls a frame early.
    _settling = moving;
    if (stateNotifier.value != gameState) stateNotifier.value = gameState;
  }

  void _applyShot(ShotCommand command) {
    _pocketedBeforeShot = _pocketedIds(_lastSnapshot);
    // Contact tracking is per shot: what the cue ball hits first, and whether
    // anything reaches a cushion, decide legality and cannot be recovered once
    // the table is at rest.
    _sim.beginShot();
    _pendingShot = command;
    _settling = true;
  }

  /// Rack a fresh game. Players take turns to break, so finishing a game hands
  /// the next break to the other one.
  void resetGame() {
    if (_rules.state.isGameOver) _breaker = _breaker.other;
    _sim = PoolSimulation();
    _rules = PoolRulesEngine(breaker: _breaker);
    _settling = false;
    _pendingShot = null;
    _accumulator = 0;
    _pocketedBeforeShot = const <int>{};
    _aim = null;
    _placing = null;
    _striking = false;
    _lastSnapshot = _sim.snapshot();
    stateNotifier.value = _rules.state;
    _publishJump();
  }

  @override
  void update(double dt) {
    super.update(dt);
    _advanceStrike(dt);
    // A client owns no simulation; its state arrives over the wire.
    if (mode != PoolMode.client) _advanceSimulation(dt);
    _motion.advance(_shownSnapshot, dt, smooth: mode == PoolMode.client);
  }

  void _advanceSimulation(double dt) {
    _advanceResync(dt);
    _accumulator += dt;
    const maxAccumulator = PoolSimulation.fixedDt * _maxCatchUpSteps;
    if (_accumulator > maxAccumulator) _accumulator = maxAccumulator;
    while (_accumulator >= PoolSimulation.fixedDt) {
      _advance();
      _accumulator -= PoolSimulation.fixedDt;
    }
  }

  void _advanceStrike(double dt) {
    if (!_striking) return;
    _strikeProgress += dt / _strikeDuration;
    if (_strikeProgress < 1) return;
    _striking = false;
    final shot = _aim;
    _aim = null;
    if (shot != null) shoot(shot);
  }

  void _advanceResync(double dt) {
    final left = _resyncIn;
    if (left == null) return;
    _resyncIn = left > dt ? left - dt : null;
    if (_resyncIn == null) _publishJump();
  }

  void _advance() {
    final shot = _pendingShot;
    if (shot != null) {
      _pendingShot = null;
      _lastSnapshot = _sim.step(<ShotCommand>[shot]);
      _publish();
      return;
    }
    if (_settling) {
      _lastSnapshot = _sim.step();
      if (_sim.isAtRest) _resolveShot();
      _publish();
    }
  }

  void _publish() => onAuthoritativeState?.call(_lastSnapshot);

  void _publishJump() {
    onDiscontinuity?.call();
    _publish();
  }

  void _resolveShot() {
    _settling = false;
    final after = _lastSnapshot;
    final pocketedNow = _pocketedIds(after).difference(_pocketedBeforeShot);
    final cuePocketed = after.balls.first.pocketed;
    _rules.applyShot(
      ShotOutcome(
        pocketed: pocketedNow,
        cuePocketed: cuePocketed,
        firstBallStruck: _sim.firstBallStruck,
        railContacted: _sim.railContacted,
      ),
    );
    if (!_rules.state.isGameOver) {
      _sim
        ..respawnCue()
        // Only an 8-ball that dropped on the break leaves the game going.
        ..respotEight();
      _lastSnapshot = _sim.snapshot();
    }
    stateNotifier.value = _rules.state;
  }

  Set<int> _pocketedIds(PoolSnapshot snap) => <int>{
    for (final ball in snap.balls)
      if (ball.pocketed) ball.id,
  };

  /// The table as the player should see it, with any carried cue ball in hand.
  PoolSnapshot get _shownSnapshot => switch (_placing) {
    (final x, final y) => _lastSnapshot.withCueAt(x, y),
    null => _lastSnapshot,
  };

  @override
  Color backgroundColor() => PoolArt.floor;

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    final art = this.art;
    if (art == null) return;
    final painter = PoolPainter(canvas, viewport, art)
      ..paintTable()
      ..paintBalls(_motion.balls);
    if (canPlaceCue && _aim == null) {
      final cue = _shownSnapshot.balls.first;
      painter.paintPickUpRing(Offset(cue.x, cue.y));
    }
    painter.paintAim(
      _lastSnapshot,
      _aim,
      strikeProgress: _striking ? _strikeProgress : 0,
    );
  }
}
