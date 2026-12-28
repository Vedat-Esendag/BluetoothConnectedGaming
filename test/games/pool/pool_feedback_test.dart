import 'dart:io';

import 'package:bluetooth_connected_gaming/games/pool/pool_feedback.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_sounds.dart';
import 'package:bluetooth_connected_gaming/games/pool/pool_table_event.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockSounds extends Mock implements PoolSounds {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockSounds sounds;
  late DateTime now;
  late PoolFeedback feedback;
  late List<Object?> haptics;

  setUpAll(() => registerFallbackValue(PoolSound.click));

  setUp(() {
    sounds = _MockSounds();
    now = DateTime(2026);
    feedback = PoolFeedback(sounds: sounds, now: () => now);
    haptics = <Object?>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments);
          }
          return null;
        });
  });

  List<PoolSound> played() => verify(
    () => sounds.play(captureAny(), volume: any(named: 'volume')),
  ).captured.cast<PoolSound>();

  void hit(double strength) =>
      feedback.play(PoolTableEvent(PoolTableEventKind.ballHit, strength));

  test('each kind of contact has its own sound', () {
    feedback
      ..play(const PoolTableEvent(PoolTableEventKind.cueStrike, 0.5))
      ..play(const PoolTableEvent(PoolTableEventKind.ballHit, 0.5))
      ..play(const PoolTableEvent(PoolTableEventKind.cushionHit, 0.5))
      ..play(const PoolTableEvent(PoolTableEventKind.ballDrop, 0.5));

    expect(played(), <PoolSound>[
      PoolSound.cue,
      PoolSound.click,
      PoolSound.cushion,
      PoolSound.drop,
    ]);
  });

  test('a harder hit is louder, and a very hard one cracks', () {
    hit(0.25);
    verify(() => sounds.play(PoolSound.click, volume: 0.5)).called(1);
    now = now.add(const Duration(seconds: 1));
    hit(1);
    verify(() => sounds.play(PoolSound.crack, volume: 1)).called(1);
  });

  test('a break is a few sounds, not one for every ball', () {
    hit(0.5);
    for (var i = 0; i < 14; i++) {
      hit(0.3);
    }
    hit(0.6);
    hit(0.9);
    hit(1);
    expect(played(), <PoolSound>[PoolSound.click, PoolSound.crack]);

    now = now.add(const Duration(milliseconds: 40));
    hit(0.3);
    expect(played(), <PoolSound>[PoolSound.click]);
  });

  test('balls that barely touch make no sound', () {
    hit(0.01);
    verifyNever(() => sounds.play(any(), volume: any(named: 'volume')));
    expect(haptics, isEmpty);
  });

  test('a drop is felt even right after the hit that caused it', () {
    hit(0.5);
    feedback
      ..play(const PoolTableEvent(PoolTableEventKind.cushionHit, 0.5))
      ..play(const PoolTableEvent(PoolTableEventKind.ballDrop, 0.5));

    expect(haptics, <String>[
      'HapticFeedbackType.lightImpact',
      'HapticFeedbackType.mediumImpact',
    ]);
  });

  test('taps when the turn comes round', () {
    feedback.yourTurn();
    expect(haptics, <String>['HapticFeedbackType.lightImpact']);
  });

  test('is silent once disposed', () {
    feedback.dispose();
    verify(sounds.dispose).called(1);
    hit(1);
    verifyNever(() => sounds.play(any(), volume: any(named: 'volume')));
  });

  test('every sound has a plain WAV recording', () {
    for (final sound in PoolSound.values) {
      final bytes = File(
        'assets/pool/sounds/${sound.name}.wav',
      ).readAsBytesSync();
      expect(String.fromCharCodes(bytes.take(4)), 'RIFF');
    }
  });
}
