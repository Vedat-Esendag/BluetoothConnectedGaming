import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bluetooth_connected_gaming/games/pool/pool_ball_motion.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

/// The rendered table and cue, and the shader that lights the balls (ADR-0014).
///
/// The sizes here describe the pictures made by `tool/art/`. Change both
/// together.
class PoolArt {
  PoolArt._(this._table, this._cue, this._numbers, ui.FragmentProgram program)
    : _ball = program.fragmentShader();

  /// Read everything from the asset bundle.
  static Future<PoolArt> load() async {
    final (table, cue, numbers, program) = await (
      _image('assets/pool/table.jpg'),
      _image('assets/pool/cue.webp'),
      _image('assets/pool/numbers.png'),
      ui.FragmentProgram.fromAsset('shaders/pool_ball.frag'),
    ).wait;
    return PoolArt._(table, cue, numbers, program);
  }

  static Future<ui.Image> _image(String asset) async {
    final buffer = await rootBundle.loadBuffer(asset);
    final codec = await ui.instantiateImageCodecFromBuffer(buffer);
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  /// The floor round the table, for wherever the picture does not reach.
  static const Color floor = Color(0xFF493424);

  /// What the pictures cover, in table units. The table's is upright.
  static const Size _tableSize = Size(22, 32);
  static const Size _cueSize = Size(12.2, 0.4);

  /// 1 to 7, 8, and 1 to 7 again as the stripes 9 to 15.
  static const List<Color> _colors = <Color>[
    Color(0xFFF2A600),
    Color(0xFF123A9C),
    Color(0xFFC8191E),
    Color(0xFF4B1D74),
    Color(0xFFE65A00),
    Color(0xFF0B6B3C),
    Color(0xFF6E1220),
    Color(0xFF0C0C0E),
  ];

  final ui.Image _table;
  final ui.Image _cue;
  final ui.Image _numbers;
  final ui.FragmentShader _ball;

  /// Free the pictures. Nothing may be painted afterwards.
  void dispose() {
    _table.dispose();
    _cue.dispose();
    _numbers.dispose();
    _ball.dispose();
  }

  /// The table standing upright round [center], or lying on its side.
  void paintTable(
    Canvas canvas,
    Offset center,
    double scale, {
    required bool isUpright,
  }) {
    canvas
      ..save()
      ..translate(center.dx, center.dy);
    if (!isUpright) canvas.rotate(math.pi / 2);
    _paintImage(
      canvas,
      _table,
      Rect.fromCenter(
        center: Offset.zero,
        width: _tableSize.width * scale,
        height: _tableSize.height * scale,
      ),
    );
    canvas.restore();
  }

  /// The cue and its shadow, with the tip at [tip] and the butt towards
  /// [direction], in radians.
  void paintCue(
    Canvas canvas,
    Offset tip,
    double direction,
    double scale, {
    double opacity = 1,
  }) {
    final butt = Offset.fromDirection(direction, _cueSize.width * scale);
    if (opacity < 1) {
      canvas.saveLayer(
        Rect.fromPoints(tip, tip + butt).inflate(scale),
        Paint()..color = Color.fromRGBO(0, 0, 0, opacity),
      );
    }
    canvas
      // The butt is held higher than the tip, so its shadow falls further off.
      ..drawLine(
        tip + const Offset(1, 2),
        tip + butt + const Offset(6, 10),
        Paint()
          ..color = const Color(0x73000000)
          ..strokeWidth = _cueSize.height * scale * 0.6
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      )
      ..save()
      ..translate(tip.dx, tip.dy)
      ..rotate(direction);
    _paintImage(
      canvas,
      _cue,
      Rect.fromLTWH(
        0,
        -_cueSize.height * scale / 2,
        _cueSize.width * scale,
        _cueSize.height * scale,
      ),
    );
    canvas.restore();
    if (opacity < 1) canvas.restore();
  }

  /// The soft shadow under a ball at [center].
  void paintBallShadow(Canvas canvas, Offset center, double radius) {
    final middle = center + Offset(radius * 0.22, radius * 0.3);
    canvas.drawCircle(
      middle,
      radius * 1.5,
      Paint()
        ..shader = ui.Gradient.radial(
          middle,
          radius * 1.5,
          const <Color>[
            Color(0x99000000),
            Color(0x80000000),
            Color(0x00000000),
          ],
          const <double>[0, 0.5, 1],
        ),
    );
  }

  /// The ball numbered [id], turned as [spin] says.
  ///
  /// [place] is where it lies in table units from the middle of the table, as
  /// seen on the screen; the lamps' reflection moves with it.
  void paintBall(
    Canvas canvas,
    int id,
    Offset center,
    double radius, {
    BallSpin spin = BallSpin.facing,
    Offset place = Offset.zero,
  }) {
    final color = _colors[id == 0 ? 0 : (id - 1) % 8];
    final uniforms = <double>[
      center.dx,
      center.dy,
      radius,
      place.dx,
      place.dy,
      ...spin.axes,
      _linear(color.r),
      _linear(color.g),
      _linear(color.b),
      id.toDouble(),
    ];
    for (final (i, value) in uniforms.indexed) {
      _ball.setFloat(i, value);
    }
    _ball.setImageSampler(0, _numbers, filterQuality: FilterQuality.low);
    canvas.drawCircle(center, radius + 1, Paint()..shader = _ball);
  }

  static double _linear(double channel) => math.pow(channel, 2.2).toDouble();

  static void _paintImage(Canvas canvas, ui.Image image, Rect target) =>
      canvas.drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        target,
        Paint()..filterQuality = FilterQuality.medium,
      );
}
