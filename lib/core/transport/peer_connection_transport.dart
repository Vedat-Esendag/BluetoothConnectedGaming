import 'dart:async';

import 'package:bluetooth_connected_gaming/core/peer_message.dart';
import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/core/transport/frame_codec.dart';
import 'package:bluetooth_connected_gaming/core/transport/peer_connection.dart';
import 'package:flutter/foundation.dart';

/// The concrete [PeerTransport] (#16): frames messages onto a byte
/// [PeerConnection] and validates everything coming back.
///
/// This class is where golden rule #2 is actually enforced. Inbound bytes pass
/// five gates before a game ever sees them:
///
/// 1. **Reassembly** — chunks are rejoined into frames, with the peer's declared
///    length bounded so it cannot drive an allocation (ADR-0010).
/// 2. **Validation** — every frame goes through [PeerMessage.fromWire]; a throw
///    means a hostile or garbage frame and the frame is dropped.
/// 3. **Vocabulary** — the type must be one ADR-0005 defines. An unknown type
///    is dropped here so it can never reach game logic.
/// 4. **Identity** — the first valid frame pins the peer's `senderId`; frames
///    claiming a different sender (or the local device's own id) are dropped.
///    There is exactly one legitimate remote sender in a two-device session.
/// 5. **Replay** — `seq` must strictly increase; replayed or reordered frames
///    are dropped (#29).
///
/// A frame failing 2–5 is dropped silently and the session continues. A framing
/// violation (gate 1) is different: it means the byte boundaries themselves are
/// untrustworthy, so the session is torn down.
///
/// Outbound frames are **serialized**: a frame's chunks share one ordered
/// stream with every other frame's, so two overlapping `send` calls interleaving
/// their chunks would corrupt the stream and — per gate 1 — kill the session.
/// Each send therefore queues behind the last.
///
/// A `state` frame is a whole snapshot, so a newer one **replaces** one still
/// waiting its turn: on a slow link the peer gets fewer frames, never old ones.
///
/// A **failed write ends the session**. The peer may hold half a frame, and a
/// game waiting for an answer to it would wait for ever, so [send] reports any
/// link error as [PeerConnectionClosed].
///
/// The transport also owns **liveness** (ADR-0012), because the radio does not
/// reliably report a peer that was killed or walked off. Each side pings, and
/// a peer silent for [maxSilentBeats] beats is gone; a peer leaving on purpose
/// says so with `bye`. Neither type ever reaches a game.
class PeerConnectionTransport implements PeerTransport {
  /// Wrap an already-connected [connection]. [localPeerId] must satisfy
  /// [PeerMessage]'s id pattern — it is stamped onto every outbound frame.
  PeerConnectionTransport({
    required PeerConnection connection,
    required String localPeerId,
    Duration heartbeat = const Duration(seconds: 2),
  }) : _connection = connection,
       _localPeerId = localPeerId {
    _bytesSub = _connection.incomingBytes.listen(
      _onBytes,
      onError: _onStreamError,
    );
    _stateSub = _connection.stateChanges.listen(_onStateChange);
    _heartbeat = Timer.periodic(heartbeat, (_) => _beat());
  }

  /// Beats without a single valid frame before the peer counts as gone.
  ///
  /// Counted in beats rather than wall-clock time so that a phone waking from
  /// suspension gives its peer a chance to speak before giving up on it.
  static const int maxSilentBeats = 4;

  /// How long saying goodbye may hold up a disconnect.
  static const Duration _byeTimeout = Duration(milliseconds: 500);

  final PeerConnection _connection;
  final String _localPeerId;

  final FrameReassembler _reassembler = FrameReassembler();
  final StreamController<PeerMessage> _incoming =
      StreamController<PeerMessage>.broadcast();
  final StreamController<PeerConnectionState> _connectionState =
      StreamController<PeerConnectionState>.broadcast();

  StreamSubscription<Uint8List>? _bytesSub;
  StreamSubscription<PeerConnectionState>? _stateSub;

  /// Tail of the outbound write chain; every send appends to it.
  Future<void> _writes = Future<void>.value();

  /// The `state` frame at the tail of the queue, if it has not started writing.
  _QueuedState? _waitingState;

  late final Timer _heartbeat;
  int _silentBeats = 0;
  bool _pingQueued = false;

  int _outboundSeq = 0;
  String? _peerId;
  int _lastAcceptedSeq = -1;
  Future<void>? _ending;
  int _droppedFrames = 0;

  bool get _closed => _ending != null;

  @override
  String get localPeerId => _localPeerId;

  @override
  Stream<PeerMessage> get incoming => _incoming.stream;

  @override
  Stream<PeerConnectionState> get connectionState => _connectionState.stream;

  @override
  PeerConnectionState get state =>
      _closed ? PeerConnectionState.disconnected : _connection.state;

  /// Number of inbound frames rejected by gates 2–5, for diagnostics and the
  /// smoke-test runbook (#26). A steadily climbing count on a healthy link
  /// means the two devices disagree about the protocol.
  int get droppedFrameCount => _droppedFrames;

  @override
  Future<void> send(MessageType type, Map<String, Object?> payload) {
    if (_closed || _connection.state != PeerConnectionState.connected) {
      throw const PeerConnectionClosed('cannot send on a closed transport');
    }
    if (type != MessageType.state) {
      // Later state must not overtake this message.
      _waitingState = null;
      return _enqueue(() => _writeFrame(type, payload));
    }

    final waiting = _waitingState;
    if (waiting != null) {
      waiting.payload = payload;
      return waiting.written;
    }
    final queued = _QueuedState(payload);
    _waitingState = queued;
    return queued.written = _enqueue(() {
      if (identical(_waitingState, queued)) _waitingState = null;
      return _writeFrame(type, queued.payload);
    });
  }

  /// Chain onto the previous write so each frame's chunks stay contiguous.
  Future<void> _enqueue(Future<void> Function() write) {
    // `_writes` must never carry an error forward, or one failed send would
    // poison every later one.
    final queued = _writes.then((_) => write());
    _writes = queued.catchError((Object _) {});
    return queued;
  }

  Future<void> _writeFrame(
    MessageType type,
    Map<String, Object?> payload,
  ) async {
    if (_closed || _connection.state != PeerConnectionState.connected) {
      throw const PeerConnectionClosed(
        'link dropped before the frame was '
        'written',
      );
    }
    await _writeChunks(type, payload);
  }

  Future<void> _writeChunks(
    MessageType type,
    Map<String, Object?> payload,
  ) async {
    final message = PeerMessage(
      type: type.wire,
      senderId: _localPeerId,
      seq: _outboundSeq++,
      payload: payload,
    );
    final chunks = chunkFrame(
      message.toWire(),
      maxChunkBytes: _connection.maxChunkBytes,
    );
    try {
      for (final chunk in chunks) {
        await _connection.send(chunk);
      }
    } on Object catch (error) {
      unawaited(_end(sayBye: false));
      throw PeerConnectionClosed('write failed: $error');
    }
  }

  @override
  Future<void> disconnect() => _end(sayBye: true);

  /// Close the session once, whoever or whatever ended it. Later callers wait
  /// for the same teardown.
  Future<void> _end({required bool sayBye}) =>
      _ending ??= _tearDown(sayBye: sayBye);

  Future<void> _tearDown({required bool sayBye}) async {
    _heartbeat.cancel();
    await _bytesSub?.cancel();
    await _stateSub?.cancel();
    if (!_connectionState.isClosed) {
      _connectionState.add(PeerConnectionState.disconnected);
    }
    if (sayBye && _connection.state == PeerConnectionState.connected) {
      await _sendBye();
    }
    await _connection.close();
    await _incoming.close();
    await _connectionState.close();
  }

  /// Tell the peer this is deliberate, so it need not wait out the silence.
  /// Best effort: a link too stuck to carry it is a link the peer will time out.
  Future<void> _sendBye() async {
    // Behind the frame being written, or its remaining chunks would corrupt.
    final bye = _writes.then(
      (_) => _writeChunks(MessageType.bye, const <String, Object?>{}),
    );
    try {
      await bye.timeout(_byeTimeout);
    } on Object {
      // Nothing to do: the link is being closed either way.
    }
  }

  void _beat() {
    if (++_silentBeats > maxSilentBeats) {
      // The peer may only have been asleep, and an iPhone host cannot drop the
      // link itself, so say goodbye in case it is listening again.
      unawaited(_end(sayBye: true));
      return;
    }
    // At most one ping waits, so a stalled link does not collect them.
    if (_pingQueued) return;
    _pingQueued = true;
    unawaited(_ping());
  }

  Future<void> _ping() async {
    try {
      await _enqueue(
        () => _writeFrame(MessageType.ping, const <String, Object?>{}),
      );
    } on Object {
      // A dead link shows up as silence; there is nothing to add here.
    } finally {
      _pingQueued = false;
    }
  }

  void _onBytes(Uint8List chunk) {
    // The session may already have been declared compromised; teardown is
    // asynchronous, so bytes must not slip through the gap.
    if (_closed) return;

    final List<Uint8List> frames;
    try {
      frames = _reassembler.addChunk(chunk);
    } on FrameProtocolError catch (error) {
      // The stream's byte boundaries are no longer trustworthy (ADR-0010):
      // there is no safe way to resynchronise, so end the session.
      _fail(error);
      return;
    }
    for (final frame in frames) {
      final message = _accept(frame);
      if (message == null) continue;
      _silentBeats = 0;
      if (message.type == MessageType.ping.wire) continue;
      if (message.type == MessageType.bye.wire) {
        unawaited(_end(sayBye: false));
        return;
      }
      if (!_incoming.isClosed) _incoming.add(message);
    }
  }

  /// Runs gates 2–5. Returns null for a frame that must not reach game code.
  PeerMessage? _accept(Uint8List frame) {
    final PeerMessage message;
    try {
      message = PeerMessage.fromWire(frame);
    } on PeerMessageError {
      _drop();
      return null;
    }

    if (MessageType.tryParse(message.type) == null) {
      _drop();
      return null;
    }

    if (message.senderId == _localPeerId) {
      // Nothing legitimate claims this device's own id.
      _drop();
      return null;
    }

    final knownPeer = _peerId;
    if (knownPeer == null) {
      _peerId = message.senderId;
    } else if (message.senderId != knownPeer) {
      _drop();
      return null;
    }

    if (message.seq <= _lastAcceptedSeq) {
      _drop();
      return null;
    }
    _lastAcceptedSeq = message.seq;
    return message;
  }

  /// Count a rejected frame.
  ///
  /// Deliberately does not log per frame. A hostile peer can produce rejects
  /// as fast as it can write, and Flutter's `debugPrint` queues into an
  /// unbounded buffer that drains at ~1 KB/s — so a log line per dropped frame
  /// is itself a remote memory-exhaustion vector. The count is the signal;
  /// milestones are logged in debug builds only.
  void _drop() {
    _droppedFrames++;
    if (kDebugMode && _isLogMilestone(_droppedFrames)) {
      debugPrint(
        'PeerConnectionTransport: $_droppedFrames inbound frames dropped',
      );
    }
  }

  static bool _isLogMilestone(int count) =>
      count == 1 || count == 10 || count == 100 || count % 1000 == 0;

  void _onStreamError(Object error, StackTrace stackTrace) => _fail(error);

  void _onStateChange(PeerConnectionState state) {
    if (state == PeerConnectionState.disconnected) {
      // A reconnect is a new session (ADR-0010), so this one is over.
      unawaited(_end(sayBye: false));
      return;
    }
    if (!_connectionState.isClosed) _connectionState.add(state);
  }

  void _fail(Object error) {
    if (_closed) return;
    if (!_incoming.isClosed) _incoming.addError(error);
    unawaited(_end(sayBye: false));
  }
}

/// A `state` payload waiting to be written, replaceable until it is.
class _QueuedState {
  _QueuedState(this.payload);

  Map<String, Object?> payload;
  late final Future<void> written;
}
