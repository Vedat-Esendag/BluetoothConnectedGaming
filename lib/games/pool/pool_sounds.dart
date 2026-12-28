import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

/// One of Pool's recordings, named after its file in `assets/pool/sounds/`.
enum PoolSound { cue, click, crack, cushion, drop }

/// Plays Pool's sounds through the phone's speaker (ADR-0015).
///
/// Never throws: a phone that cannot play sound can still play Pool.
class PoolSounds {
  PoolSounds._(this._sources);

  /// Starts the audio engine and reads every sound into memory, so that each
  /// plays the moment it is asked for. Null if this device cannot play them.
  static Future<PoolSounds?> load() async {
    _users++;
    try {
      final engine = SoLoud.instance;
      if (!engine.isInitialized) {
        await engine.init(bufferSize: _bufferSize, channels: Channels.mono);
      }
      return PoolSounds._(<PoolSound, AudioSource>{
        for (final sound in PoolSound.values)
          sound: await engine.loadAsset(
            'assets/pool/sounds/${sound.name}.wav',
          ),
      });
    } on Object catch (error) {
      debugPrint('PoolSounds: playing without sound: $error');
      _release();
      return null;
    }
  }

  /// About 12 ms at 44.1 kHz, too short to hear as a delay.
  static const int _bufferSize = 512;

  /// Games sharing the one engine. A game can still be loading when the player
  /// has left it and started the next.
  static int _users = 0;

  static void _release() {
    _users--;
    if (_users == 0) unawaited(SoLoud.instance.deinitAsync());
  }

  final Map<PoolSound, AudioSource> _sources;

  /// Plays [sound] at [volume], from 0 to 1, over whatever is playing.
  void play(PoolSound sound, {required double volume}) {
    try {
      SoLoud.instance.play(_sources[sound]!, volume: volume);
    } on Object catch (error) {
      debugPrint('PoolSounds: could not play ${sound.name}: $error');
    }
  }

  /// Lets go of the speaker, unless another game has it by now.
  void dispose() => _release();
}
