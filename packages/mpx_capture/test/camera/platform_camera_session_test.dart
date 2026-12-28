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

  test('a photo carries the angle that levels it from the way up at the '
      'shutter; without a reading, and for a video, there is none', () async {
    const file = <String, Object?>{
      'path': '/shot',
      'size': 1,
      'width': 3,
      'height': 4,
    };
    var photo = <String, Object?>{};
    messenger
      ..setMockMethodCallHandler(
        methods,
        (call) async => switch (call.method) {
          'cameraOpen' => <String, Object?>{'state': 'available'},
          'cameraPhoto' => {...file, ...photo},
          'cameraRecordStop' => file,
          _ => null,
        },
      )
      ..setMockStreamHandler(
        events,
        MockStreamHandler.inline(onListen: (arguments, events) {}),
      );
    final session = await const PlatformCameraSessions().open();
    Future<double?> shoot(Map<String, Object?> tilt) async {
      photo = tilt;
      final output = await session.capturePhoto(outputPath: '/shot');
      return output.levelAngle?.degrees;
    }

    // Ten degrees clockwise past the quarter the photo was saved in.
    const up = [-9.6610, -1.7035, 0.0];
    expect(
      await shoot({'up': up, 'upTurns': 1, 'facesUser': false}),
      closeTo(10, 0.01),
    );
    expect(
      await shoot({'up': up, 'upTurns': 1, 'facesUser': true}),
      closeTo(-10, 0.01),
    );
    expect(await shoot({}), isNull);

    await session.startRecording(outputPath: '/shot');
    expect((await session.stopRecording()).levelAngle, isNull);
    await session.dispose();
  });
}
