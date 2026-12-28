import 'dart:math' as math;

import 'package:bluetooth_connected_gaming/games/pool/pool_aim.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_art.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_ball_motion.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_frame.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_geometry.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_painter.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_playback.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_request.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_rules_engine.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_simulation.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_snapshot.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_table_event.dart';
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
/// [onFrame] and a client asks for things through [onRequest].
/// `PoolNetworkBinding` is what connects those to a `GameSession`.
class PoolGame extends FlameGame {
  PoolGame({
    PoolSimulation? simulation,
    PoolRulesEngine? rules,
    PoolPlayer breaker = PoolPlayer.one,
    this.mode = PoolMode.local,
  }) : _sim = simulation ?? PoolSimulation(),
       _rules = rules ?? PoolRulesEngine(breaker: breaker),
       _breaker = breaker;

  /// Cap on physics catch-up per frame, so a long pause (e.g. backgrounding)
  /// doesn't trigger a huge burst of steps in a single update.
  static const int _maxCatchUpSteps = 8;

  /// How long a shot goes on after its last ball drops, in simulation steps, so
  /// that a cue ball is seen to fall before it is back on the table.
  static const int _dropSteps = 24;

  /// How often a client shows the host what it is lining up, in seconds.
  static const double _aimInterval = 0.1;

  /// How strong a hit must be to be worth hearing.
  static const double _audible = 0.01;

  /// How loud a ball dropping is. Neither phone knows how fast it fell.
  static const double _dropStrength = 0.6;

  /// Whether this device simulates, or renders what it is told.
  final PoolMode mode;

  /// Called on the host after every update with the authoritative state. Null
  /// for a local or client game.
  ValueChanged<PoolFrame>? onFrame;

  /// Called on a client when the player does something, so it can be sent to the
  /// host instead of decided locally, with a number for the host's frames to
  /// refer to. Null for a local or host game.
  void Function(PoolRequest request, int number)? onRequest;

  /// Called as anything a player would hear happens on this screen.
  ValueChanged<PoolTableEvent>? onTableEvent;

  PoolSimulation _sim;
  PoolRulesEngine _rules;

  /// The current rules/turn state, for the HUD to observe.
  late final ValueNotifier<PoolGameState> stateNotifier = ValueNotifier(
    mode == PoolMode.client
        ? const PoolGameState(currentPlayer: PoolPlayer.one)
        : _rules.state,
  );

  /// [canShoot], for the controls to observe.
  late final ValueNotifier<bool> canShootNotifier = ValueNotifier(canShoot);

  /// The latest snapshot, refreshed as the sim steps and read by the renderer —
  /// avoids allocating a new snapshot every render frame.
  late PoolSnapshot _lastSnapshot = _sim.snapshot();

  final PoolBallMotion _motion = PoolBallMotion();
  final PoolPlayback _playback = PoolPlayback();

  double _clock = 0;
  double _accumulator = 0;
  ShotCommand? _pendingShot;
  bool _settling = false;
  int _stepsSinceDrop = _dropSteps;

  /// How many requests a client has made, and which one the table must wait
  /// for, if any. Frames sent before the host saw that one are out of date.
  int _asked = 0;
  int? _awaited;

  /// The latest request the host has dealt with. Host only.
  int _answered = 0;
  PoolPlayer _breaker;
  PoolHits _hits = (ball: 0, cushion: 0);
  Set<int> _pocketedBeforeShot = const <int>{};

  double? _aimAngle;
  double _power = 0;
  (double, double)? _placing;
  (double, double) _pickedUpFrom = (0, 0);
  _Stroke? _stroke;
  _OpponentCue? _opponentCue;
  PoolRequest? _lastShown;
  double _shownAt = 0;

  /// The seat this device plays. The host is Player 1 (#13); in local play the
  /// one device plays both seats.
  PoolPlayer get localSeat =>
      mode == PoolMode.client ? PoolPlayer.two : PoolPlayer.one;

  /// Whether the local player may shoot right now: the table is at rest, the
  /// game is ongoing, and — in a two-device match — it is this player's turn.
  bool get canShoot {
    final state = gameState;
    final isSwinging = _stroke?.isSwinging ?? false;
    if (_settling || isSwinging || state.isGameOver) return false;
    if (mode == PoolMode.local) return true;
    return state.currentPlayer == localSeat;
  }

  /// Whether balls are still rolling.
  bool get isMoving => _settling;

  /// Whether the local player may move the cue ball before shooting.
  bool get canPlaceCue => canShoot && gameState.mayPlaceCue;

  /// The shot the local player is lining up, or null when they may not. Its
  /// power is 0 until the cue is drawn back.
  ShotCommand? get aim => !canShoot || _placing != null
      ? null
      : ShotCommand(
          angle: _aimAngle ??= openingAim(_lastSnapshot, gameState),
          power: _power,
          side: tip.dx,
          height: tip.dy,
        );

  /// Turn the cue by [angle] radians round the cue ball.
  void turnAim(double angle) {
    final aim = this.aim;
    if (aim != null) _aimAngle = aim.angle + angle;
  }

  /// Point the cue at ([x], [y]), or at the middle of a ball touched there.
  void pointAim(double x, double y) {
    if (aim != null) _aimAngle = aimAt(_lastSnapshot, x, y);
  }

  /// How far the cue is drawn back, as shot power from 0 to 1.
  double get power => _power;
  set power(double value) => _power = aim == null ? 0 : value;

  /// Where the cue will strike: right and up are positive, each -1 to 1.
  Offset tip = Offset.zero;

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

  /// Swing the cue at the current [aim]. Does nothing unless it is drawn back.
  void strike() {
    final shot = aim;
    if (shot == null || shot.power < ShotCommand.minPower) return;
    _startStroke(_Stroke(shot, _lastSnapshot));
    // The host hears at once, so the swing here covers the time that takes.
    if (mode == PoolMode.client) _request(shot);
  }

  /// Take a shot as the local player, without the swing.
  ///
  /// On a client this does not touch the simulation — the shot is handed to
  /// [onRequest] and only becomes real when the host's next state frame says
  /// so. Ignored while the table is settling, the game is over, or it is the
  /// other player's turn.
  void shoot(ShotCommand command) {
    if (!canShoot) return;
    if (mode == PoolMode.client) {
      _request(command);
    } else {
      _applyShot(command);
    }
  }

  void _request(ShotCommand command) {
    // Hold further shots until the host answers. It always does: with the
    // rolling table, or with the unchanged one if it refuses.
    _settling = true;
    _ask(ShotRequest(command), isAwaited: true);
  }

  void _ask(PoolRequest request, {bool isAwaited = false}) {
    final number = ++_asked;
    if (isAwaited) {
      _awaited = number;
      _lastShown = null;
    }
    onRequest?.call(request, number);
  }

  /// Ask the host for the table as it is. Client only.
  void sync() => _ask(const SyncRequest());

  void _startStroke(_Stroke stroke) {
    _stroke = stroke;
    if (stroke.isOpponent) return;
    _aimAngle = null;
    _power = 0;
    tip = Offset.zero;
  }

  /// Pick up the cue ball if ([x], [y]) is on it and the player may move it.
  bool startPlacing(double x, double y) {
    const reach = PoolTable.ballRadius * 3;
    final cue = _lastSnapshot.balls.first;
    final isOnCue = (Offset(x, y) - Offset(cue.x, cue.y)).distance <= reach;
    if (!canPlaceCue || !isOnCue) return false;
    _placing = _pickedUpFrom = (cue.x, cue.y);
    _power = 0;
    return true;
  }

  /// Carry the cue ball to ([x], [y]), or as near as the cushions and, for a
  /// break, the head string allow. Where another ball is in the way it stays at
  /// the last spot where it could rest.
  void movePlacing(double x, double y) {
    if (_placing == null) return;
    const edgeX = PoolTable.halfWidth - PoolTable.ballRadius;
    const edgeY = PoolTable.halfHeight - PoolTable.ballRadius;
    final isBreak = gameState.isBreak;
    final spot = (
      x.clamp(-edgeX, isBreak ? PoolTable.headString : edgeX),
      y.clamp(-edgeY, edgeY),
    );
    final isClear = PoolTable.isClear(
      _lastSnapshot,
      spot.$1,
      spot.$2,
      ignoring: PoolRulesEngine.cueBall,
      behindHeadString: isBreak,
    );
    if (isClear) _placing = spot;
  }

  /// Let the cue forward again and put a carried cue ball back.
  void cancelGesture() {
    _power = 0;
    if (_placing == null) return;
    _placing = null;
    if (mode != PoolMode.client) return;
    // The host has been moving the ball along with the finger.
    final (x, y) = _pickedUpFrom;
    _placeOnHost(x, y);
  }

  /// Put the cue ball down where it was carried.
  void endPlacing() {
    final spot = _placing;
    _placing = null;
    if (spot == null || !canPlaceCue) return;
    final (x, y) = spot;
    _aimAngle = null;
    if (mode == PoolMode.client) {
      _placeOnHost(x, y);
    } else if (_placeCue(x, y)) {
      _lastSnapshot = _sim.snapshot();
    }
  }

  void _placeOnHost(double x, double y) {
    // Shown at once so the ball does not jump back while the host answers.
    _lastSnapshot = _lastSnapshot.withCueAt(x, y);
    _ask(PlaceCueRequest(x, y), isAwaited: true);
  }

  bool _placeCue(double x, double y) =>
      _sim.placeCue(x, y, behindHeadString: _rules.state.isBreak);

  /// Start the next game. Either player may ask once this one is over.
  void rematch() {
    if (mode == PoolMode.client) {
      _ask(const RematchRequest());
    } else {
      resetGame();
    }
  }

  /// Act on something the client asked for. Host only.
  ///
  /// The host is the authority (ADR-0003), so everything is re-checked here
  /// rather than trusting that the client asked at a legal moment: a client
  /// that shoots out of turn — buggy or hostile — changes nothing. Either way
  /// the next frame says that request [number] has been dealt with, and shows
  /// the true state.
  void applyRemoteRequest(PoolRequest request, {int number = 0}) {
    if (mode != PoolMode.host) return;
    // An aim is only for show, so it needs no answer.
    if (request is! AimRequest) _answered = number;
    final state = _rules.state;
    final isTheirTurn =
        !_settling &&
        !state.isGameOver &&
        state.currentPlayer == PoolPlayer.two;
    switch (request) {
      case ShotRequest(:final shot)
          when isTheirTurn && shot.power >= ShotCommand.minPower:
        _startStroke(_Stroke.landed(shot, _lastSnapshot));
        _raise(PoolTableEventKind.cueStrike, shot.power);
        _applyShot(shot);
      case AimRequest(:final shot) when isTheirTurn:
        _showOpponent(shot);
      case RematchRequest() when state.isGameOver:
        resetGame();
      case PlaceCueRequest(:final x, :final y)
          when isTheirTurn && state.mayPlaceCue && _placeCue(x, y):
        _lastSnapshot = _sim.snapshot();
        // They no longer aim from where they did.
        _opponentCue = null;
      default:
        break;
    }
  }

  /// Take the host's authoritative state, to be shown when its moment comes.
  /// Client only.
  void applyRemoteFrame(PoolFrame frame) {
    if (mode == PoolMode.client) _playback.add(frame);
  }

  void _adopt(PoolFrame frame) {
    final awaited = _awaited;
    if (awaited != null) {
      if (frame.answered < awaited) return;
      _awaited = null;
      final isRefused = !frame.moving && frame.gameState == gameState;
      if (isRefused && (_stroke?.isSwinging ?? false)) _stroke = null;
    }
    final hadStarted = _settling;
    _raiseDrops(_lastSnapshot, frame.snapshot);
    _raiseHits((ball: frame.ballHit, cushion: frame.cushionHit));

    final cue = frame.cue;
    final theirs = _opponentCue;
    if (cue != null && cue.released) {
      if (_stroke == null) {
        _startStroke(_Stroke(cue.shot, frame.snapshot, isOpponent: true));
      }
    } else if (cue != null) {
      _showOpponent(cue.shot);
    } else {
      // The frame with the cue let go never made it here.
      if (frame.moving && !hadStarted && _stroke == null && theirs != null) {
        _startStroke(
          _Stroke.landed(theirs.target, _lastSnapshot),
        );
        _raise(PoolTableEventKind.cueStrike, theirs.target.power);
      }
      _opponentCue = null;
    }

    _lastSnapshot = frame.snapshot;
    // The host owns "is the table still moving": a client that guessed would
    // re-enable its own controls a frame early.
    _settling = frame.moving;
    if (stateNotifier.value != frame.gameState) {
      stateNotifier.value = frame.gameState;
    }
  }

  void _showOpponent(ShotCommand shot) {
    final cue = _opponentCue;
    if (cue == null) {
      _opponentCue = _OpponentCue(shot);
    } else {
      cue.target = shot;
    }
  }

  void _applyShot(ShotCommand command) {
    _pocketedBeforeShot = _pocketedIds(_lastSnapshot);
    _opponentCue = null;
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
    _rules = PoolRulesEngine(
      breaker: _breaker,
      gamesWon: _rules.state.gamesWon,
    );
    _settling = false;
    _pendingShot = null;
    _accumulator = 0;
    _stepsSinceDrop = _dropSteps;
    _pocketedBeforeShot = const <int>{};
    _aimAngle = null;
    _power = 0;
    _placing = null;
    _stroke = null;
    _opponentCue = null;
    _lastSnapshot = _sim.snapshot();
    stateNotifier.value = _rules.state;
  }

  @override
  void update(double dt) {
    super.update(dt);
    _clock += dt;
    _advanceStroke(dt);
    _opponentCue?.advance(dt);
    // A client owns no simulation; its state arrives over the wire.
    if (mode == PoolMode.client) {
      _playback.advance(dt).forEach(_adopt);
      _showHost();
    } else {
      _advanceSimulation(dt);
    }
    if (mode == PoolMode.host) _publish();
    canShootNotifier.value = canShoot;
    _motion.advance(_shownSnapshot, dt);
  }

  void _advanceSimulation(double dt) {
    _accumulator += dt;
    const maxAccumulator = PoolSimulation.fixedDt * _maxCatchUpSteps;
    if (_accumulator > maxAccumulator) _accumulator = maxAccumulator;
    while (_accumulator >= PoolSimulation.fixedDt) {
      _advance();
      _accumulator -= PoolSimulation.fixedDt;
    }
  }

  void _advanceStroke(double dt) {
    final stroke = _stroke;
    if (stroke == null) return;
    final wasSwinging = stroke.isSwinging;
    // A shot sent to the host waits just short of the ball, so that the ball
    // moves off as the cue lands and not a moment later.
    final isWaiting = !stroke.isOpponent && _awaited != null;
    stroke.advance(dt, isWaiting: isWaiting);
    if (stroke.isOver) _stroke = null;
    if (!wasSwinging || stroke.isSwinging) return;
    _raise(PoolTableEventKind.cueStrike, stroke.shot.power);
    if (mode != PoolMode.client) _applyShot(stroke.shot);
  }

  /// Let the host see what is being lined up here, if it has changed.
  void _showHost() {
    if (_clock - _shownAt < _aimInterval) return;
    final request = switch ((_placing, aim)) {
      ((final x, final y), _) => PlaceCueRequest(x, y, isCarrying: true),
      (null, final ShotCommand shot) => AimRequest(shot),
      _ => null,
    };
    if (request == null || request == _lastShown) return;
    _lastShown = request;
    _shownAt = _clock;
    _ask(request);
  }

  void _publish() {
    final stroke = _stroke;
    final aim = this.aim;
    onFrame?.call(
      PoolFrame(
        clock: _clock,
        snapshot: _shownSnapshot,
        gameState: gameState,
        moving: _settling,
        answered: _answered,
        cue: stroke != null && stroke.isSwinging
            ? PoolCue(stroke.shot, released: true)
            : aim == null
            ? null
            : PoolCue(aim),
        ballHit: _hits.ball,
        cushionHit: _hits.cushion,
      ),
    );
    _hits = (ball: 0, cushion: 0);
  }

  void _advance() {
    if (!_settling) return;
    final shot = _pendingShot;
    _pendingShot = null;
    final before = _lastSnapshot;
    _lastSnapshot = _sim.step(<ShotCommand>[?shot]);
    final hits = _sim.takeHits();
    _hits = (
      ball: math.max(_hits.ball, hits.ball),
      cushion: math.max(_hits.cushion, hits.cushion),
    );
    _raiseHits(hits);
    final hasDropped = _raiseDrops(before, _lastSnapshot);
    _stepsSinceDrop = hasDropped ? 0 : _stepsSinceDrop + 1;
    if (_sim.isAtRest && _stepsSinceDrop >= _dropSteps) _resolveShot();
  }

  void _raise(PoolTableEventKind kind, double strength) =>
      onTableEvent?.call(PoolTableEvent(kind, strength));

  void _raiseHits(PoolHits hits) {
    if (hits.ball >= _audible) _raise(PoolTableEventKind.ballHit, hits.ball);
    if (hits.cushion >= _audible) {
      _raise(PoolTableEventKind.cushionHit, hits.cushion);
    }
  }

  /// Returns whether there were any.
  bool _raiseDrops(PoolSnapshot before, PoolSnapshot after) {
    final dropped = _pocketedIds(after).difference(_pocketedIds(before));
    for (var i = 0; i < dropped.length; i++) {
      _raise(PoolTableEventKind.ballDrop, _dropStrength);
    }
    return dropped.isNotEmpty;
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
    null when mode == PoolMode.client => _playback.between(_lastSnapshot),
    null => _lastSnapshot,
  };

  @override
  Color backgroundColor() => PoolArt.floor;

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    final art = this.art;
    if (art == null) return;
    final painter = PoolPainter(canvas, viewport, art)..paintTable();
    if (canPlaceCue && gameState.isBreak) painter.paintHeadString();
    painter.paintBalls(_motion.balls);
    if (canPlaceCue) {
      final cue = _shownSnapshot.balls.first;
      painter.paintPickUpRing(Offset(cue.x, cue.y));
    }
    final stroke = _stroke;
    if (stroke != null) {
      painter.paintAim(
        stroke.table,
        stroke.shot,
        strikeProgress: stroke.progress,
        isOpponent: stroke.isOpponent,
      );
    } else if (_opponentCue case final cue?) {
      painter.paintAim(
        _lastSnapshot,
        cue.shown,
        strikeProgress: 0,
        isOpponent: true,
      );
    } else {
      painter.paintAim(_lastSnapshot, aim, strikeProgress: 0);
    }
  }
}

/// A released cue: the swing up to the ball, then the follow-through.
class _Stroke {
  _Stroke(this.shot, this.table, {this.isOpponent = false}) : progress = 0;

  /// One already at the ball. Used for a shot from the other phone, which has
  /// shown the swing there while the shot was on its way.
  _Stroke.landed(this.shot, this.table) : isOpponent = true, progress = 1;

  /// How long the swing and the follow-through take, in seconds.
  static const double _swing = 0.07;
  static const double _followThrough = 0.25;

  /// Where a swing pauses for the host.
  static const double _nearlyThere = 0.9;

  final ShotCommand shot;

  /// The table as it was when the cue was let go.
  final PoolSnapshot table;

  final bool isOpponent;

  /// From 0 when let go, through 1 at the ball, to 2 when it is over.
  double progress;

  bool get isSwinging => progress < 1;
  bool get isOver => progress >= 2;

  /// Move on by [dt] seconds, but not reach the ball while [isWaiting].
  void advance(double dt, {bool isWaiting = false}) => progress = isSwinging
      ? math.min(isWaiting ? _nearlyThere : 1, progress + dt / _swing)
      : progress + dt / _followThrough;
}

/// The other player's cue, which is heard of only now and then, turned smoothly
/// towards where it was last said to be.
class _OpponentCue {
  _OpponentCue(this.target) : shown = target;

  static const double _catchUpTime = 0.06;

  ShotCommand target;
  ShotCommand shown;

  void advance(double dt) {
    final share = 1 - math.exp(-dt / _catchUpTime);
    final turn = target.angle - shown.angle;
    // The short way round.
    final shortest = math.atan2(math.sin(turn), math.cos(turn));
    shown = ShotCommand(
      angle: shown.angle + shortest * share,
      power: shown.power + (target.power - shown.power) * share,
    );
  }
}
