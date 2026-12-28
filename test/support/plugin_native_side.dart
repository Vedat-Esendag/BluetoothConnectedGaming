import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers a native call. Throwing makes the plugin see a platform error.
typedef NativeCall = Object? Function(List<Object?> args);

/// Stands in for the Kotlin/Swift half of the `bluetooth_low_energy` plugin.
///
/// Everything above the platform channel is the plugin's own code, so a test
/// using this sees which calls the plugin refuses, not what a mock allows.
class PluginNativeSide {
  PluginNativeSide(this._package, this._codec);

  final String _package;
  final MessageCodec<Object?> _codec;

  /// Answer the calls of [api] with [handlers].
  void handle(String api, Map<String, NativeCall> handlers) {
    for (final MapEntry(key: name, value: call) in handlers.entries) {
      final channel = BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.$_package.$api.$name',
        _codec,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockDecodedMessageHandler<Object?>(channel, (message) async {
            try {
              return <Object?>[call((message as List<Object?>?) ?? const [])];
            } on Object catch (error) {
              return <Object?>['error', '$error', null];
            }
          });
    }
  }
}
