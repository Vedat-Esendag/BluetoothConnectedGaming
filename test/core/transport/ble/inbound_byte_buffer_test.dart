import 'dart:typed_data';

import 'package:bluetooth_connected_gaming/core/transport/ble/ble_platform_gaps.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('holds early bytes in order until someone listens', () async {
    final buffer = InboundByteBuffer()
      ..add(Uint8List.fromList(<int>[1]))
      ..add(Uint8List.fromList(<int>[2]));
    final received = <int>[];
    buffer.stream.listen(received.addAll);
    await pumpEventQueue();
    buffer.add(Uint8List.fromList(<int>[3]));
    await pumpEventQueue();
    expect(received, <int>[1, 2, 3]);
  });

  test('a flood before anyone listens ends the stream with an error', () async {
    final buffer = InboundByteBuffer();
    for (var i = 0; i < 100; i++) {
      buffer.add(Uint8List(512));
    }
    var bytes = 0;
    Object? error;
    var done = false;
    buffer.stream.listen(
      (chunk) => bytes += chunk.length,
      onError: (Object e) => error = e,
      onDone: () => done = true,
    );
    await pumpEventQueue();
    expect(bytes, lessThanOrEqualTo(InboundByteBuffer.maxHeldBytes));
    expect(error, isA<StateError>());
    expect(done, isTrue);
  });
}
