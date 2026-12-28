import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_segmentation/mpx_segmentation.dart';

const _methods = MethodChannel('dev.mpx.segmentation/methods');
const _progress = EventChannel('dev.mpx.segmentation/progress');

/// The native side as a test scripts it.
final class _FakeNative {
  _FakeNative() {
    _messenger
      ..setMockMethodCallHandler(_methods, (call) async {
        calls.add(call);
        return switch (call.method) {
          'prepare' => await prepare(),
          'segment' => await segment(call.arguments as Map<Object?, Object?>),
          final other => throw MissingPluginException(other),
        };
      })
      ..setMockStreamHandler(
        _progress,
        MockStreamHandler.inline(onListen: (_, events) => sink = events),
      );
  }

  static TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  final List<MethodCall> calls = [];
  MockStreamHandlerEventSink? sink;

  FutureOr<Object?> Function() prepare = () => 'available';
  FutureOr<Object?> Function(Map<Object?, Object?> still) segment = (_) => [];

  int count(String method) =>
      calls.where((call) => call.method == method).length;

  void release() => _messenger
    ..setMockMethodCallHandler(_methods, null)
    ..setMockStreamHandler(_progress, null);
}

PixelImage _still(int width, int height, {int fill = 0}) => PixelImage(
  size: MediaDimensions(width, height),
  rgba: Uint8List(width * height * 4)..fillRange(0, width * height * 4, fill),
);

Map<String, Object> _subject(int left, int top, int width, int height) => {
  'left': left,
  'top': top,
  'width': width,
  'height': height,
  'coverage': Uint8List(width * height)..fillRange(0, width * height, 0xFF),
};

TypeMatcher<SegmentationFailed> _failure(String code) =>
    isA<SegmentationFailed>().having((error) => error.code, 'code', code);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const available = SegmentationAvailability.available();
  const unavailable = SegmentationAvailability.unavailable();
  const preparing = SegmentationAvailability.preparing();

  late _FakeNative native;
  late RecordingDiagnostics diagnostics;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    native = _FakeNative();
    diagnostics = RecordingDiagnostics.install();
  });
  tearDown(() {
    native.release();
    debugDefaultTargetPlatformOverride = null;
  });

  PlatformSubjectSegmenter create() {
    final segmenter = PlatformSubjectSegmenter();
    addTearDown(segmenter.dispose);
    return segmenter;
  }

  Future<PlatformSubjectSegmenter> ready() async {
    final segmenter = create()..prepare();
    await pumpEventQueue();
    expect(segmenter.availability.value, available);
    return segmenter;
  }

  for (final answer in ['available', 'unavailable']) {
    group('a platform that answers $answer', () {
      SubjectSegmenterContract.run(() {
        native
          ..prepare = (() => answer)
          ..segment = (still) => [
            if ((still['rgba']! as Uint8List).first != 0)
              _subject(10, 5, 20, 20),
          ];
        return SubjectSegmenterHarness(
          segmenter: create(),
          withSubject: _still(40, 30, fill: 9),
          subject: (x: 20, y: 15),
          empty: _still(40, 30),
          settle: pumpEventQueue,
        );
      });
    });
  }

  group('availability', () {
    for (final (platform, reachesNative) in [
      (TargetPlatform.android, true),
      (TargetPlatform.iOS, true),
      (TargetPlatform.macOS, true),
      (TargetPlatform.windows, false),
      (TargetPlatform.linux, false),
      (TargetPlatform.fuchsia, false),
    ]) {
      test('${platform.name}: ${reachesNative ? 'asks' : 'none'}', () async {
        debugDefaultTargetPlatformOverride = platform;
        final segmenter = create();
        expect(
          segmenter.availability.value,
          reachesNative ? preparing : unavailable,
        );

        segmenter.prepare();
        await pumpEventQueue();

        expect(native.count('prepare'), reachesNative ? 1 : 0);
        expect(
          segmenter.availability.value,
          reachesNative ? available : unavailable,
        );
      });
    }

    for (final (name, answer, expected)
        in <(String, Object? Function(), SegmentationAvailability)>[
          ('available', () => 'available', available),
          ('unavailable', () => 'unavailable', unavailable),
          ('a fetch that did not finish', () => 'preparing', preparing),
          ('nothing', () => null, unavailable),
          ('an error', () => throw PlatformException(code: 'x'), unavailable),
          ('no plugin', () => throw MissingPluginException(), unavailable),
        ]) {
      test('the platform answers $name', () async {
        native.prepare = answer;
        final segmenter = create()..prepare();
        await pumpEventQueue();

        expect(segmenter.availability.value, expected);
        expect(diagnostics.events.map((event) => event.op), [
          SegmentationOp.looked,
        ]);
      });
    }

    test('follows the download, and never starts a second one', () async {
      final fetch = Completer<String>();
      native.prepare = () => fetch.future;
      final segmenter = create();
      final seen = <SegmentationAvailability>[];
      segmenter.availability.addListener(
        () => seen.add(segmenter.availability.value),
      );

      segmenter
        ..prepare()
        ..prepare();
      await pumpEventQueue();
      native.sink!
        ..success(0.25)
        ..success(1.5);
      await pumpEventQueue();
      segmenter.prepare();
      fetch.complete('available');
      await pumpEventQueue();

      expect(native.count('prepare'), 1);
      expect(seen, const [
        SegmentationAvailability.preparing(progress: 0.25),
        SegmentationAvailability.preparing(progress: 1),
        available,
      ]);
    });

    test('a fetch that fell through forgets its progress', () async {
      final fetch = Completer<String>();
      native.prepare = () => fetch.future;
      final segmenter = create()..prepare();
      await pumpEventQueue();
      native.sink!.success(0.5);
      fetch.complete('preparing');
      await pumpEventQueue();

      expect(segmenter.availability.value, preparing);
    });

    test('looks again when asked again', () async {
      native.prepare = () => 'unavailable';
      final segmenter = create()..prepare();
      await pumpEventQueue();
      expect(segmenter.availability.value, unavailable);

      native.prepare = () => 'available';
      segmenter.prepare();
      expect(
        segmenter.availability.value,
        unavailable,
        reason: 'the last answer stands until there is another',
      );
      await pumpEventQueue();
      expect(segmenter.availability.value, available);
    });

    test('two segmenters share the download', () async {
      final fetch = Completer<String>();
      native.prepare = () => fetch.future;
      final first = create()..prepare();
      final second = create()..prepare();
      await pumpEventQueue();
      native.sink!.success(0.5);
      await pumpEventQueue();

      const half = SegmentationAvailability.preparing(progress: 0.5);
      expect(first.availability.value, half);
      expect(second.availability.value, half);
      fetch.complete('available');
      await pumpEventQueue();
      expect(first.availability.value, available);
      expect(second.availability.value, available);
    });

    test('an answer after dispose is dropped', () async {
      final fetch = Completer<String>();
      native.prepare = () => fetch.future;
      final segmenter = PlatformSubjectSegmenter()..prepare();
      await pumpEventQueue();

      segmenter
        ..dispose()
        ..dispose();
      native.sink!.success(0.5);
      fetch.complete('available');
      await pumpEventQueue();

      segmenter.prepare();
      expect(native.count('prepare'), 1);
      await expectLater(
        segmenter.segment(_still(4, 4)),
        throwsA(_failure(SegmentationFailed.unavailable)),
      );
    });
  });

  group('segment', () {
    test('sends the pixels and reads every subject back', () async {
      native.segment = (_) => [
        {
          'left': 1,
          'top': 2,
          'width': 2,
          'height': 1,
          'coverage': Uint8List.fromList([255, 128]),
        },
        _subject(0, 0, 4, 1),
      ];
      final segmenter = await ready();
      final still = _still(4, 3, fill: 7);

      final found = await segmenter.segment(still);

      expect(native.calls.last.arguments, {
        'width': 4,
        'height': 3,
        'rgba': still.rgba,
      });
      expect(found.size, const MediaDimensions(4, 3));
      final [first, second] = found.instances;
      expect((first.left, first.top), (1, 2));
      expect(first.size, const MediaDimensions(2, 1));
      expect(first.coverage, [255, 128]);
      expect(second.size, const MediaDimensions(4, 1));
      expect(diagnostics.events.map((event) => event.op), [
        SegmentationOp.looked,
        SegmentationOp.segmented,
      ]);
      expect(diagnostics.events.last.fields, containsPair('instances', 2));
    });

    test('a run while it cannot is refused without asking', () async {
      await expectLater(
        create().segment(_still(4, 4)),
        throwsA(_failure(SegmentationFailed.unavailable)),
      );

      expect(native.count('segment'), 0);
      expect(diagnostics.events.map((event) => event.op), [
        SegmentationOp.failed,
      ]);
    });

    test('a model that went away makes it prepare again', () async {
      native.segment = (_) => throw PlatformException(code: 'unavailable');
      final segmenter = await ready();

      await expectLater(
        segmenter.segment(_still(4, 4)),
        throwsA(_failure(SegmentationFailed.unavailable)),
      );

      expect(segmenter.availability.value, preparing);
    });

    test('a failed run carries its code and cause, and stays ready', () async {
      final cause = PlatformException(code: 'memory', message: 'no room');
      native.segment = (_) => throw cause;
      final segmenter = await ready();

      await expectLater(
        segmenter.segment(_still(4, 4)),
        throwsA(
          _failure('memory').having(
            (error) => error.cause,
            'cause',
            isA<PlatformException>().having(
              (error) => error.message,
              'message',
              'no room',
            ),
          ),
        ),
      );

      expect(segmenter.availability.value, available);
      expect(diagnostics.events.last.op, SegmentationOp.failed);
      expect(diagnostics.events.last.fields, {'code': 'memory'});
    });

    for (final (name, answer, field) in <(String, Object?, String)>[
      ('no list', null, 'instances'),
      ('a subject that is no map', [3], 'instances'),
      ('no place', [_subject(0, 0, 2, 2)..remove('left')], 'left'),
      ('an empty size', [_subject(0, 0, 2, 2)..['width'] = 0], 'width'),
      (
        'text for a mask',
        [_subject(0, 0, 2, 2)..['coverage'] = 'x'],
        'coverage',
      ),
      ('a short mask', [_subject(0, 0, 2, 2)..['height'] = 3], 'coverage'),
      ('a subject outside the still', [_subject(3, 0, 2, 2)], 'instances'),
    ]) {
      test('an answer with $name fails typed', () async {
        native.segment = (_) => answer;
        final segmenter = await ready();

        await expectLater(
          segmenter.segment(_still(4, 4)),
          throwsA(
            _failure('malformed').having(
              (error) => error.cause,
              'cause',
              isA<FormatException>().having(
                (error) => error.message,
                'message',
                contains(field),
              ),
            ),
          ),
        );
      });
    }
  });
}
