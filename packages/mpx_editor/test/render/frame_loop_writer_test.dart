import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/src/render/motion/frame_loop_writer.dart';

void main() {
  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('frame_loop_'));
  tearDown(() => directory.deleteSync(recursive: true));

  List<String> names() => [
    for (final file in directory.listSync()) file.uri.pathSegments.last,
  ];

  for (final sample in FrameLoopSample.values) {
    test('writes the file of ${sample.name}', () async {
      final path = '${directory.path}/a.mpxf';
      final writer = await FrameLoopWriter.open(path, sample.loop);
      for (var i = 0; i < sample.loop.length; i++) {
        await writer.add(sample.pixelsOf(i));
        expect(names(), isNot(contains('a.mpxf')));
      }
      await writer.close();
      expect(names(), ['a.mpxf']);
      final bytes = File(path).readAsBytesSync();
      expect(bytes, sample.file());
      expect(writer.bytes, bytes.length);
      // It is over: nothing more to take back.
      await writer.abort();
      expect(names(), ['a.mpxf']);
    });
  }

  test('one that is given up leaves nothing', () async {
    const sample = FrameLoopSample.even;
    for (final frames in [0, 1, 5]) {
      final writer = await FrameLoopWriter.open(
        '${directory.path}/a.mpxf',
        sample.loop,
      );
      for (var i = 0; i < frames; i++) {
        await writer.add(sample.pixelsOf(i));
      }
      // With one on its way or not.
      if (frames == 5) writer.add(sample.pixelsOf(5)).ignore();
      await writer.abort();
      expect(names(), isEmpty);
    }
  });

  test('one that ends too soon fails, and leaves nothing', () async {
    const sample = FrameLoopSample.even;
    final writer = await FrameLoopWriter.open(
      '${directory.path}/a.mpxf',
      sample.loop,
    );
    await writer.add(sample.pixelsOf(0));
    await expectLater(writer.close(), throwsStateError);
    await expectLater(writer.add(sample.pixelsOf(1)), throwsStateError);
    await writer.abort();
    expect(names(), isEmpty);
  });

  test('a directory that is not there fails it at once', () async {
    await expectLater(
      FrameLoopWriter.open(
        '${directory.path}/none/a.mpxf',
        FrameLoopSample.even.loop,
      ),
      throwsA(isA<FileSystemException>()),
    );
  });
}
