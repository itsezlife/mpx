import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_core/mpx_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const methods = MethodChannel('dev.mpx.capture/methods');
  const events = EventChannel('dev.mpx.capture/events');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger
      ..setMockMethodCallHandler(methods, null)
      ..setMockStreamHandler(events, null);
  });

  test('a turn event carries the interface\'s shape with the turn; an '
      'event of the turn alone changes nothing else', () async {
    late int id;
    late MockStreamHandlerEventSink sink;
    final listening = Completer<void>();
    messenger
      ..setMockMethodCallHandler(methods, (call) async {
        if (call.method != 'cameraOpen') return null;
        id = (call.arguments as Map<Object?, Object?>)['id']! as int;
        return <String, Object?>{
          'state': 'available',
          'textureId': 7,
          'previewWidth': 1280,
          'previewHeight': 720,
          'quarterTurns': 1,
          'interfaceLandscape': false,
          'facing': 'back',
        };
      })
      ..setMockStreamHandler(
        events,
        MockStreamHandler.inline(
          onListen: (arguments, events) {
            sink = events;
            listening.complete();
          },
        ),
      );
    final session = await const PlatformCameraSessions().open();
    await listening.future;
    expect(session.value.value.quarterTurns, 1);
    expect(session.value.value.interfaceLandscape, isFalse);

    sink.success(<String, Object?>{
      'job': id,
      'type': 'camera',
      'quarterTurns': 0,
      'interfaceLandscape': true,
    });
    await pumpEventQueue();
    final now = session.value.value;
    expect(now.quarterTurns, 0);
    expect(now.interfaceLandscape, isTrue);
    expect(now.isAvailable, isTrue);
    expect(now.textureId, 7);
    expect(now.previewSize, const MediaDimensions(1280, 720));
    await session.dispose();
  });
}
