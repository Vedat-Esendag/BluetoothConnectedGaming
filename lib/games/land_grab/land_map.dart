import 'dart:math';

/// One treasure on the map.
class Treasure {
  const Treasure(this.at, this.coins);

  final Point<int> at;

  /// What it is worth.
  final int coins;
}

/// The map both players draw on, in whole map units so that both phones agree
/// on every position.
class LandMap {
  const LandMap(this.treasures);

  /// Scatter the treasures with [random]. The same source gives the same map.
  factory LandMap.scatter(Random random) {
    final spots = <Point<int>>[];
    // A crowded start can leave no room for the last spots, so begin again.
    while (spots.length < coinValues.length) {
      spots.clear();
      for (var tries = 0; tries < _maxTries; tries++) {
        final spot = Point<int>(
          _margin + random.nextInt(width - 2 * _margin + 1),
          _margin + random.nextInt(height - 2 * _margin + 1),
        );
        if (spots.every((other) => other.distanceTo(spot) >= _spacing)) {
          spots.add(spot);
        }
        if (spots.length == coinValues.length) break;
      }
    }
    return LandMap(<Treasure>[
      for (var i = 0; i < coinValues.length; i++)
        Treasure(spots[i], coinValues[i]),
    ]);
  }

  static const int width = 300;
  static const int height = 400;

  /// What the treasures of every map are worth, 13 coins in all.
  static const List<int> coinValues = <int>[1, 1, 1, 1, 2, 2, 2, 3];

  static final int totalCoins = coinValues.reduce((a, b) => a + b);

  static const int _margin = 30;
  static const int _spacing = 60;
  static const int _maxTries = 200;

  final List<Treasure> treasures;

  /// Whether [point] lies on the map.
  static bool holds(Point<int> point) =>
      point.x >= 0 && point.x <= width && point.y >= 0 && point.y <= height;
}
