import 'dart:async';
import 'dart:math';

import 'package:bluetooth_connected_gaming/games/land_grab/land_board.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_loop.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_view.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:flutter/material.dart';

/// Drawing a loop against the clock. The drawing stays in this widget until it
/// is locked in, by the player or by the clock.
class LandDrawing extends StatefulWidget {
  const LandDrawing({
    required this.view,
    required this.friend,
    required this.onLockIn,
    super.key,
  });

  /// How long a player has. Five rounds of this and their reveals take about
  /// a minute and a half.
  static const Duration drawTime = Duration(seconds: 15);

  final LandView view;
  final String friend;
  final ValueChanged<LandLoop?> onLockIn;

  @override
  State<LandDrawing> createState() => _LandDrawingState();
}

class _LandDrawingState extends State<LandDrawing>
    with SingleTickerProviderStateMixin {
  // "Reduce motion" speeds up ordinary animations, and this one is a clock.
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: LandDrawing.drawTime,
    animationBehavior: AnimationBehavior.preserve,
  );
  List<Point<int>> _stroke = const <Point<int>>[];
  LandLoop? _loop;
  bool _isLocked = false;

  bool get _canDraw => !_isLocked;

  @override
  void initState() {
    super.initState();
    _clock.addStatusListener((status) {
      if (status.isCompleted) _lockIn();
    });
    unawaited(_clock.forward().orCancel.catchError((Object _) {}));
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  void _onStroke(List<Point<int>> stroke, {required bool finished}) {
    setState(() {
      _stroke = finished ? const <Point<int>>[] : stroke;
      // A stray tap makes no loop and must not wipe out the last one.
      if (finished) _loop = LandLoop.fromStroke(stroke) ?? _loop;
    });
  }

  void _lockIn() {
    if (_isLocked) return;
    _clock.stop();
    setState(() {
      // The clock may run out before the finger lifts.
      _loop = LandLoop.fromStroke(_stroke) ?? _loop;
      _stroke = const <Point<int>>[];
      _isLocked = true;
    });
    widget.onLockIn(_loop);
  }

  @override
  Widget build(BuildContext context) {
    final map = widget.view.map!;
    final loop = _stroke.isEmpty ? _loop : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          _isLocked
              ? 'Waiting for ${widget.friend}'
              : widget.view.friendIsDone
              ? '${widget.friend} is locked in'
              : 'Circle the treasure you want',
          style: NearPlayText.subtitle,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: NearPlaySpacing.sm),
        _Clock(_clock),
        const SizedBox(height: NearPlaySpacing.md),
        Expanded(
          child: LandBoard(
            map: map,
            stroke: _stroke,
            myLoop: loop,
            mine: <int>{
              for (final (i, treasure) in map.treasures.indexed)
                if (loop != null && loop.encloses(treasure.at)) i,
            },
            onStroke: _canDraw ? _onStroke : null,
          ),
        ),
        const SizedBox(height: NearPlaySpacing.md),
        FilledButton(
          onPressed: _canDraw && loop != null ? _lockIn : null,
          child: Text(_isLocked ? 'Locked in' : 'Lock in'),
        ),
      ],
    );
  }
}

/// The time left, as a bar and in seconds.
class _Clock extends StatelessWidget {
  const _Clock(this.clock);

  final Animation<double> clock;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: clock,
      builder: (context, _) {
        final left = 1 - clock.value;
        final seconds = (left * LandDrawing.drawTime.inSeconds).ceil();
        return Row(
          children: <Widget>[
            Expanded(
              child: ExcludeSemantics(
                child: LinearProgressIndicator(value: left),
              ),
            ),
            const SizedBox(width: NearPlaySpacing.md),
            Text('$seconds s', style: NearPlayText.label),
          ],
        );
      },
    );
  }
}
