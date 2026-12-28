import 'package:bluetooth_connected_gaming/core/peer_transport.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_controller.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_die.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_match.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_screen.dart';
import 'package:bluetooth_connected_gaming/games/pass_the_cup/pass_the_cup_descriptor.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'direct_transport.dart';
import 'fixed_dice.dart';
import 'two_phones.dart';

const Key _host = Key('host');
const Key _guest = Key('guest');

Widget _phone(Key key, GameSession session, {CupMatch? match}) => MaterialApp(
  key: key,
  theme: buildNearPlayTheme(),
  home: CupScreen(session: session, match: match),
);

/// Finds [text] on one of the two phones.
Finder _on(Key phone, String text) =>
    find.descendant(of: find.byKey(phone), matching: find.text(text));

/// The faces shown on one of the two phones.
List<int?> _dice(WidgetTester tester, Key phone) => tester
    .widgetList<CupDie>(
      find.descendant(of: find.byKey(phone), matching: find.byType(CupDie)),
    )
    .map((die) => die.face)
    .toList();

void main() {
  late TwoPhones phones;

  Future<void> settle(WidgetTester tester) async {
    await tester.pump(CupController.resyncDelay * 2);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Key phone, String text) async {
    await tester.ensureVisible(_on(phone, text));
    await tester.tap(_on(phone, text));
    await settle(tester);
  }

  /// Opens the game on two phones side by side, each [size] big.
  Future<void> open(
    WidgetTester tester,
    List<int> rolls, {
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
              child: _phone(_host, phones.host, match: matchWith(rolls)),
            ),
            Expanded(child: _phone(_guest, phones.guest)),
          ],
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('two players bluff, call and go on', (tester) async {
    await open(tester, <int>[5, 5, 5, 1, 2, 3, 6, 1, 1, 1, 1, 1]);

    expect(_on(_host, 'You start: claim any hand'), findsOneWidget);
    expect(_dice(tester, _host), <int>[5, 5, 5, 1, 2]);
    expect(_on(_guest, 'Vedat has the cup'), findsOneWidget);
    expect(_dice(tester, _guest), everyElement(isNull));

    await tester.tap(find.byType(CupDie).at(3));
    await tester.tap(find.byType(CupDie).at(4));
    await tester.pump();
    await tap(tester, _host, 'Re-roll 2 dice');
    expect(_dice(tester, _host), <int>[5, 5, 5, 3, 6]);
    expect(_on(_guest, 'They re-rolled 2 dice.'), findsOneWidget);

    await tap(tester, _host, 'Four');
    await tap(tester, _host, '5');
    await tap(tester, _host, 'Claim four fives');
    expect(_on(_guest, 'Vedat claims four fives'), findsOneWidget);
    expect(_dice(tester, _guest), everyElement(isNull));

    await tap(tester, _guest, 'Call liar');
    expect(_on(_guest, 'Vedat loses a life'), findsOneWidget);
    expect(_on(_host, 'You lose a life'), findsOneWidget);
    expect(_dice(tester, _guest), <int>[5, 5, 5, 3, 6]);

    await tap(tester, _guest, 'Next round');
    expect(_on(_guest, 'Waiting for Vedat'), findsOneWidget);
    expect(_on(_host, 'You lose a life'), findsOneWidget);
    await tap(tester, _host, 'Next round');
    expect(_dice(tester, _guest), everyElement(isNull));
  });

  testWidgets('only higher claims can be picked', (tester) async {
    await open(tester, <int>[5, 5, 5, 1, 2]);
    await tap(tester, _host, 'Three');
    await tap(tester, _host, '4');
    await tap(tester, _host, 'Claim three fours');
    await tap(tester, _guest, 'Believe it and take the cup');

    expect(_on(_guest, 'Claim higher than three fours'), findsOneWidget);
    ChoiceChip chip(String label) => tester.widget<ChoiceChip>(
      find.ancestor(
        of: _on(_guest, label),
        matching: find.byType(ChoiceChip),
      ),
    );
    expect(chip('Two pairs').onSelected, isNull);
    expect(chip('6').onSelected, isNull, reason: 'no kind picked yet');

    await tap(tester, _guest, 'Three');
    expect(chip('4').onSelected, isNull);
    expect(chip('5').onSelected, isNotNull);
    await tap(tester, _guest, 'Full house');
    expect(chip('1').onSelected, isNotNull);
  });

  testWidgets('the match ends with a winner and a rematch', (tester) async {
    await open(tester, <int>[
      for (var i = 0; i < 4; i++) ...<int>[5, 5, 5, 1, 2],
    ]);
    for (var round = 1; round <= 3; round++) {
      await tap(tester, _host, 'Five');
      await tap(tester, _host, '6');
      await tap(tester, _host, 'Claim five sixes');
      expect(_on(_guest, 'Believe it and take the cup'), findsNothing);
      await tap(tester, _guest, 'Call liar');
      final next = round < 3 ? 'Next round' : 'Play again';
      if (round == 3) {
        expect(_on(_guest, 'You win!'), findsOneWidget);
        expect(_on(_host, 'Sam wins'), findsOneWidget);
      }
      await tap(tester, _host, next);
      await tap(tester, _guest, next);
    }
    expect(_on(_host, 'You start: claim any hand'), findsOneWidget);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await open(
      tester,
      <int>[5, 5, 5, 1, 2],
      size: const Size(320, 568),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    await tap(tester, _host, 'Full house');
    await tap(tester, _host, '5');
    await tap(tester, _host, 'Claim full house, fives');
    expect(tester.takeException(), isNull);
  });

  testWidgets('explains the rules', (tester) async {
    await open(tester, <int>[5, 5, 5, 1, 2]);
    await tester.tap(find.byTooltip('How to play').first);
    await tester.pumpAndSettle();
    expect(_on(_host, 'How to play'), findsOneWidget);
    expect(find.textContaining('Hands from low to high'), findsOneWidget);
  });

  testWidgets('says so when the link drops', (tester) async {
    await open(tester, <int>[5, 5, 5, 1, 2]);
    await phones.host.transport.disconnect();
    await settle(tester);
    expect(_on(_host, 'Connection lost'), findsOneWidget);
    expect(_on(_guest, 'Connection lost'), findsOneWidget);
  });

  testWidgets('needs a session', (tester) async {
    const game = PassTheCupDescriptor();
    expect((game.minPlayers, game.maxPlayers), (2, 2));
    await tester.pumpWidget(
      MaterialApp(home: Builder(builder: (context) => game.build(context))),
    );
    expect(find.textContaining('needs a second player'), findsOneWidget);
  });
}
