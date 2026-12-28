import 'dart:math';

/// A closed loop. The last point joins back to the first.
class LandLoop {
  LandLoop(List<Point<int>> points)
    : assert(
        points.length >= minPoints && points.length <= maxPoints,
        'a loop has $minPoints to $maxPoints points',
      ),
      points = List<Point<int>>.unmodifiable(points);

  static const int minPoints = 3;

  /// Keeps a loop small enough to cross a slow link quickly.
  static const int maxPoints = 64;

  /// The least a drawn loop measures in one direction. Smaller than a treasure,
  /// so anything under it is a finger that brushed the map.
  static const int minSize = 16;

  /// A shake of the finger this small, in map units, is not part of the shape.
  static const double _wobble = 2;

  final List<Point<int>> points;

  /// The loop a finger drew, or null if it hardly moved.
  ///
  /// Small wobbles are smoothed away, so a shaky line costs no length.
  static LandLoop? fromStroke(List<Point<int>> stroke) {
    if (stroke.length < minPoints || _isTiny(stroke)) return null;
    final points = _simplify(stroke);
    return points.length < minPoints ? null : LandLoop(points);
  }

  static bool _isTiny(List<Point<int>> stroke) {
    final xs = stroke.map((point) => point.x);
    final ys = stroke.map((point) => point.y);
    return xs.reduce(max) - xs.reduce(min) < minSize &&
        ys.reduce(max) - ys.reduce(min) < minSize;
  }

  /// How long the line is, the closing stretch included, in whole map units.
  late final int length = _measure();

  int _measure() {
    var total = 0.0;
    var from = points.last;
    for (final to in points) {
      total += from.distanceTo(to);
      from = to;
    }
    return total.round();
  }

  /// Whether the loop goes around [point].
  ///
  /// Counts the turns made around it, so a line that crosses itself, as most
  /// do where the ends meet, still encloses everything it goes around.
  bool encloses(Point<int> point) {
    var turns = 0;
    var from = points.last;
    for (final to in points) {
      final side =
          (to.x - from.x) * (point.y - from.y) -
          (point.x - from.x) * (to.y - from.y);
      if (from.y <= point.y) {
        if (to.y > point.y && side > 0) turns++;
      } else if (to.y <= point.y && side < 0) {
        turns--;
      }
      from = to;
    }
    return turns != 0;
  }

  /// Keeps the points that shape the line most, at most [maxPoints] of them,
  /// and drops any that are within [_wobble] of the line without them
  /// (Ramer–Douglas–Peucker, farthest point first).
  static List<Point<int>> _simplify(List<Point<int>> stroke) {
    final keep = <int>{0, stroke.length - 1};
    final spans = <_Span>[_Span(stroke, 0, stroke.length - 1)];
    while (keep.length < maxPoints) {
      final span = spans.reduce((a, b) => b.distance > a.distance ? b : a);
      if (span.distance <= _wobble) break;
      keep.add(span.farthest);
      spans
        ..remove(span)
        ..add(_Span(stroke, span.first, span.farthest))
        ..add(_Span(stroke, span.farthest, span.last));
    }
    return <Point<int>>[
      for (final i in keep.toList()..sort()) stroke[i],
    ];
  }
}

/// A straight stretch between two points of a stroke, and the point in between
/// that strays farthest from it.
class _Span {
  _Span(List<Point<int>> stroke, this.first, this.last) : farthest = first {
    for (var i = first + 1; i < last; i++) {
      final d = _distance(stroke[i], stroke[first], stroke[last]);
      if (d > distance) {
        farthest = i;
        distance = d;
      }
    }
  }

  final int first;
  final int last;
  int farthest;
  double distance = 0;

  /// How far [point] is from the stretch between [a] and [b].
  static double _distance(Point<int> point, Point<int> a, Point<int> b) {
    final along = b - a;
    final squared = along.x * along.x + along.y * along.y;
    if (squared == 0) return point.distanceTo(a);
    final offset = point - a;
    final t = ((offset.x * along.x + offset.y * along.y) / squared).clamp(
      0.0,
      1.0,
    );
    final dx = offset.x - along.x * t;
    final dy = offset.y - along.y * t;
    return sqrt(dx * dx + dy * dy);
  }
}
