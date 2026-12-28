import 'dart:math';

import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_board.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_controller.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_drawing.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_grab_descriptor.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_map.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_match.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_screen.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'direct_transport.dart';
import 'two_phones.dart';

const Key _host = Key('host');
const Key _guest = Key('guest');

/// The treasure worth three coins, last in every map.
final int _best = LandMap.coinValues.length - 1;

Widget _phone(Key key, GameSession session, {LandMatch? match}) => MaterialApp(
  key: key,
  theme: buildNearPlayTheme(),
  home: LandScreen(session: session, match: match),
);

Finder _in(Key phone, Finder matching) =>
    find.descendant(of: find.byKey(phone), matching: matching);

/// Finds [text] on one of the two phones.
Finder _on(Key phone, String text) => _in(phone, find.text(text));

void main() {
  late TwoPhones phones;

  /// Long enough for messages and page changes, and far too short for the
  /// drawing clock, which pumpAndSettle would run down.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(LandController.resyncDelay);
    }
  }

  Future<void> tap(WidgetTester tester, Key phone, String text) async {
    await tester.tap(_on(phone, text));
    await settle(tester);
  }

  LandBoard board(WidgetTester tester, Key phone) =>
      tester.widget<LandBoard>(_in(phone, find.byType(LandBoard)));

  /// Puts a finger on [phone]'s map and draws through [points].
  Future<TestGesture> draw(
    WidgetTester tester,
    Key phone,
    List<Point<int>> points,
  ) async {
    final paper = tester.getRect(
      _in(
        phone,
        find.descendant(
          of: find.byType(LandBoard),
          matching: find.byType(Listener),
        ),
      ),
    );
    final scale = paper.width / LandMap.width;
    Offset at(Point<int> p) => paper.topLeft + Offset(p.x * scale, p.y * scale);
    final finger = await tester.startGesture(at(points.first));
    for (final point in points.skip(1)) {
      await finger.moveTo(at(point));
    }
    await tester.pump();
    return finger;
  }

  /// Draws a square around one treasure and lifts the finger.
  Future<void> circle(
    WidgetTester tester,
    Key phone,
    int treasure, {
    int reach = 24,
  }) async {
    final at = board(tester, phone).map.treasures[treasure].at;
    final finger = await draw(tester, phone, <Point<int>>[
      at + Point<int>(-reach, -reach),
      at + Point<int>(reach, -reach),
      at + Point<int>(reach, reach),
      at + Point<int>(-reach, reach),
    ]);
    await finger.up();
    await tester.pump();
  }

  /// Opens the game on two phones side by side, each [size] big.
  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    final (hostEnd, guestEnd) = DirectTransport.pair();
    phones = TwoPhones(hostEnd, guestEnd);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = Size(size.width * 2, size.height);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: <Widget>[
            Expanded(
              child: _phone(
                _host,
                phones.host,
                match: LandMatch(random: Random(1)),
              ),
            ),
            Expanded(child: _phone(_guest, phones.guest)),
          ],
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> start(WidgetTester tester) async {
    await tap(tester, _host, 'Start');
    expect(_on(_host, 'Waiting for Sam'), findsOneWidget);
    await tap(tester, _guest, 'Start');
    expect(_on(_host, 'Round 1 of 5'), findsOneWidget);
  }

  testWidgets('two players draw in secret and see the outcome', (tester) async {
    await open(tester);
    await start(tester);

    await circle(tester, _host, _best);
    expect(board(tester, _host).mine, <int>{_best});
    await tap(tester, _host, 'Lock in');
    expect(_on(_host, 'Waiting for Sam'), findsOneWidget);
    expect(_on(_guest, 'Vedat is locked in'), findsOneWidget);
    expect(board(tester, _guest).friendLoop, isNull);
    expect(board(tester, _guest).myLoop, isNull);

    await circle(tester, _guest, _best, reach: 18);
    await tap(tester, _guest, 'Lock in');
    expect(_on(_guest, 'You took 3, Vedat took 0'), findsOneWidget);
    expect(_on(_host, 'You took 0, Sam took 3'), findsOneWidget);
    expect(
      _on(_guest, 'Your loop was shorter, so you got what both circled.'),
      findsOneWidget,
    );
    expect(
      _on(_host, "Sam's loop was shorter, so they got what both circled."),
      findsOneWidget,
    );
    expect(board(tester, _guest).friendLoop, isNotNull);
    expect(board(tester, _host).theirs, <int>{_best});

    await tap(tester, _guest, 'Next round');
    expect(_on(_guest, 'Waiting for Vedat'), findsOneWidget);
    await tap(tester, _host, 'Next round');
    expect(_on(_guest, 'Round 2 of 5'), findsOneWidget);
    expect(board(tester, _guest).myLoop, isNull);
  });

  testWidgets('a new loop replaces the last, but a stray tap does not', (
    tester,
  ) async {
    await open(tester);
    await start(tester);
    await circle(tester, _host, 0);
    await circle(tester, _host, 1);
    expect(board(tester, _host).mine, <int>{1});

    final finger = await draw(tester, _host, const <Point<int>>[
      Point<int>(5, 5),
      Point<int>(9, 5),
      Point<int>(9, 9),
    ]);
    await finger.up();
    await tester.pump();
    expect(board(tester, _host).mine, <int>{1});
  });

  testWidgets('a second finger does not bend the line', (tester) async {
    await open(tester);
    await start(tester);
    final first = await draw(tester, _host, const <Point<int>>[
      Point<int>(50, 50),
      Point<int>(100, 50),
    ]);
    final palm = await draw(tester, _host, const <Point<int>>[
      Point<int>(250, 350),
      Point<int>(200, 350),
    ]);
    expect(board(tester, _host).stroke, const <Point<int>>[
      Point<int>(50, 50),
      Point<int>(100, 50),
    ]);
    await palm.up();
    await first.up();
  });

  testWidgets('the clock locks in whatever is drawn', (tester) async {
    await open(tester);
    await start(tester);
    final at = board(tester, _host).map.treasures[_best].at;
    final finger = await draw(tester, _host, <Point<int>>[
      at + const Point<int>(-20, -20),
      at + const Point<int>(20, -20),
      at + const Point<int>(20, 20),
      at + const Point<int>(-20, 20),
    ]);
    await tester.pump(LandDrawing.drawTime);
    await settle(tester);
    await finger.up();
    expect(_on(_host, 'You took 3, Sam took 0'), findsOneWidget);
    expect(_on(_host, 'Sam drew no loop in time.'), findsOneWidget);
    expect(_on(_guest, 'You drew no loop in time.'), findsOneWidget);
  });

  testWidgets('the clock keeps its pace with reduced motion', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await open(tester);
    await start(tester);
    await tester.pump(LandDrawing.drawTime ~/ 2);
    await tester.pump();
    expect(_on(_host, 'Lock in'), findsOneWidget);
  });

  testWidgets('the match ends with a winner and a rematch', (tester) async {
    await open(tester);
    await start(tester);
    for (var round = 1; round <= 5; round++) {
      await circle(tester, _host, _best);
      await tap(tester, _host, 'Lock in');
      await circle(tester, _guest, 0);
      await tap(tester, _guest, 'Lock in');
      if (round == 5) break;
      await tap(tester, _host, 'Next round');
      await tap(tester, _guest, 'Next round');
    }
    expect(_on(_host, 'You win!'), findsOneWidget);
    expect(_on(_guest, 'Vedat wins'), findsOneWidget);
    expect(_on(_guest, '15'), findsOneWidget);
    await tap(tester, _host, 'Play again');
    await tap(tester, _guest, 'Play again');
    expect(_on(_guest, 'Round 1 of 5'), findsOneWidget);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await open(tester, size: const Size(320, 568), textScale: 2);
    await start(tester);
    final paper = tester.getSize(_in(_host, find.byType(LandBoard)));
    expect(paper.height, greaterThan(200));
    await circle(tester, _host, _best);
    await tap(tester, _host, 'Lock in');
    await circle(tester, _guest, _best, reach: 18);
    await tap(tester, _guest, 'Lock in');
    expect(_on(_guest, 'Next round'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('explains the rules', (tester) async {
    await open(tester);
    await start(tester);
    await tester.tap(find.byTooltip('How to play').first);
    await settle(tester);
    expect(_on(_host, 'How to play'), findsOneWidget);
  });

  testWidgets('says so when the link drops', (tester) async {
    await open(tester);
    await start(tester);
    await phones.host.transport.disconnect();
    await settle(tester);
    expect(_on(_host, 'Connection lost'), findsOneWidget);
    expect(_on(_guest, 'Connection lost'), findsOneWidget);
  });

  testWidgets('needs a session', (tester) async {
    const game = LandGrabDescriptor();
    expect((game.minPlayers, game.maxPlayers), (2, 2));
    await tester.pumpWidget(
      MaterialApp(home: Builder(builder: (context) => game.build(context))),
    );
    expect(find.textContaining('needs a second player'), findsOneWidget);
  });
}
