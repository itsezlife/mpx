import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_library/mpx_library.dart';

const _methods = MethodChannel('dev.mpx.library/methods');

// The channel `file_selector` answers on when no platform package
// registered itself (as under test). A pick through it on Android carries
// every picked file's whole bytes over the channel.
const _fileSelector = MethodChannel('plugins.flutter.io/file_selector');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const codec = StandardMethodCodec();

  late Directory cache;
  late List<MethodCall> calls;
  late List<MethodCall> fileSelectorCalls;
  // Bytes that crossed the plugin's channel, both ways.
  late int channelBytes;
  // What the native pick answers.
  late List<Map<String, Object?>> picked;

  setUp(() {
    cache = Directory.systemTemp.createTempSync('mpx_pick_');
    calls = [];
    fileSelectorCalls = [];
    channelBytes = 0;
    picked = [];
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger
      ..setMockMethodCallHandler(_methods, (call) async {
        calls.add(call);
        channelBytes += codec.encodeMethodCall(call).lengthInBytes;
        final answer = switch (call.method) {
          'pickDocuments' => picked,
          _ => null,
        };
        channelBytes += codec.encodeSuccessEnvelope(answer).lengthInBytes;
        return answer;
      })
      ..setMockMethodCallHandler(_fileSelector, (call) async {
        fileSelectorCalls.add(call);
        return [for (final file in picked) file['path']];
      });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger
      ..setMockMethodCallHandler(_methods, null)
      ..setMockMethodCallHandler(_fileSelector, null);
    cache.deleteSync(recursive: true);
  });

  // A large copy the native side made in its cache: sparse, so the test
  // holds none of its bytes either.
  Map<String, Object?> copyOf(String name, int size) {
    final file = File('${cache.path}/$name');
    final handle = file.openSync(mode: FileMode.write)..truncateSync(size);
    handle.closeSync();
    return {
      'path': file.path,
      'name': name,
      'size': size,
      'mime': 'video/mp4',
      'modifiedMs': 1764400000000,
    };
  }

  group('NativeFileIntake on Android', () {
    test(
      'a multi-pick of large files carries paths only, never bytes',
      () async {
        const size = 185 * 1024 * 1024;
        picked = [for (var i = 0; i < 24; i++) copyOf('clip-$i.mp4', size)];
        final intake = await PlatformIntake.fileIntake();

        final files = await intake.pickFiles();

        expect(
          fileSelectorCalls,
          isEmpty,
          reason: 'file_selector reads every file whole on Android',
        );
        expect(calls.map((call) => call.method), ['pickDocuments']);
        expect(calls.single.arguments, {
          'multiple': true,
          'mimeTypes': <String>[],
        });
        expect(
          channelBytes,
          lessThan(16 * 1024),
          reason: 'the channel carries the files\' facts, not their bytes',
        );
        expect(files, hasLength(24));
        for (final (i, file) in files.indexed) {
          expect(file.source, IntakeSource.path('${cache.path}/clip-$i.mp4'));
          expect(file.name, 'clip-$i.mp4');
          expect(file.size, size);
          expect(file.mimeType, 'video/mp4');
          expect(
            file.modified,
            DateTime.fromMillisecondsSinceEpoch(1764400000000),
          );
          // What the upload reads: the copy at the path.
          final path = (file.source as IntakeSource$Path).path;
          expect(File(path).lengthSync(), size);
        }
      },
    );

    test('a single pick asks for one file over the filter\'s types', () async {
      picked = [copyOf('a.jpg', 10)];
      final intake = await PlatformIntake.fileIntake();

      final files = await intake.pickFiles(
        filter: IntakeFilter.imagesAndVideos,
        multiple: false,
      );

      expect(calls.single.arguments, {
        'multiple': false,
        'mimeTypes': ['image/*', 'video/*'],
      });
      expect(files.single.name, 'a.jpg');
    });

    test('a dismissed dialog picks nothing', () async {
      final intake = await PlatformIntake.fileIntake();

      expect(await intake.pickFiles(), isEmpty);
    });

    test('a file the native side could not describe throws a '
        'FormatException naming the field', () async {
      picked = [
        {'path': '/x', 'name': 'x', 'mime': null},
      ];
      final intake = await PlatformIntake.fileIntake();

      await expectLater(
        intake.pickFiles(),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('size'),
          ),
        ),
      );
    });
  });
}
