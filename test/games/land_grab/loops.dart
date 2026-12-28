import 'dart:math';

import 'package:bluetooth_connected_gaming/games/land_grab/land_loop.dart';

/// A square loop around [centre], reaching [reach] map units each way.
LandLoop squareAround(Point<int> centre, {int reach = 20}) =>
    LandLoop(<Point<int>>[
      centre + Point<int>(-reach, -reach),
      centre + Point<int>(reach, -reach),
      centre + Point<int>(reach, reach),
      centre + Point<int>(-reach, reach),
    ]);

/// A loop around the whole map.
final LandLoop everything = LandLoop(const <Point<int>>[
  Point<int>(0, 0),
  Point<int>(300, 0),
  Point<int>(300, 400),
  Point<int>(0, 400),
]);

/// A loop around the whole map, only shorter than [everything].
final LandLoop almostEverything = LandLoop(const <Point<int>>[
  Point<int>(10, 10),
  Point<int>(290, 10),
  Point<int>(290, 390),
  Point<int>(10, 390),
]);
