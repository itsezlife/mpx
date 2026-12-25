import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

import '../support/swift_checks.dart';

/// The frame an output time shows, as a file, so that the readers in Swift and
/// in Kotlin are held to the numbers of [FrameLoop.frameAt]. `startUs` is where
/// in the source the output starts, `timeUs` the time of a frame in the source.
void main() {
  const folder = 'test/edit/frame_loops';

  List<String> cases() {
    final lines = ['periodUs,frameRate,startUs,timeUs,frame'];
    for (final (period, rate) in [
      (1000000, 30),
      (3000000, 30),
      (2017000, 30),
      (2016666, 30),
      (217000, 30),
      (1500000, 24),
      (33333, 30),
      (10000, 30),
    ]) {
      final loop = FrameLoop(
        size: const MediaDimensions(1, 1),
        period: Duration(microseconds: period),
        frameRate: rate,
      );
      void hold(int start, int time) => lines.add(
        [
          period,
          rate,
          start,
          time,
          loop.frameAt(Duration(microseconds: time - start)),
        ].join(','),
      );
      for (final start in [0, 700000, 715123]) {
        // Frames of 30, 29.97 and 60 a second, at the start, at the turn of
        // the loop and far on.
        for (final (number, step) in [(1, 30.0), (1001, 30000.0), (1, 60.0)]) {
          for (final n in [0, 1, 7]) {
            for (final round in [0, 1, 5]) {
              final frame = (round * period * step / number / 1e6).round() + n;
              hold(start, start + (frame * number / step * 1e6).round());
            }
          }
        }
        // As a container that counts in milliseconds tells it.
        for (final frame in [1, 2, 31, 100]) {
          hold(start, start + (frame * 1000 / 30).round() * 1000);
        }
        // An hour in.
        hold(start, start + 3600000000);
      }
    }
    return lines;
  }

  test('the table of the native tests is what the rule says', () {
    expect(File('$folder/cases.csv').readAsLinesSync(), cases());
  });

  group('Swift', () {
    late SwiftChecks swift;
    setUpAll(() async => swift = await SwiftChecks.compile());
    tearDownAll(() => swift.close());

    test('shows the frame of the table', () async {
      expect(await swift.run(['timing', folder]), isNull);
    });

    for (final sample in FrameLoopSample.values) {
      test('reads every pixel of ${sample.name}', () async {
        final out = swift.file('${sample.name}.raw');
        final path = '$folder/${sample.fileName}';
        expect(await swift.run(['unpack', path, out.path]), isNull);
        expect(out.readAsBytesSync(), [
          for (var i = 0; i < sample.loop.length; i++) ...sample.pixelsOf(i),
        ]);
      });
    }

    for (final name in FrameLoopSample.damaged().keys) {
      test('refuses $name', () async {
        final out = swift.file('damaged.raw');
        expect(
          await swift.run(['unpack', '$folder/$name', out.path]),
          contains('damaged'),
        );
        expect(out.existsSync(), isFalse);
      });
    }

    test('refuses a file that is not there', () async {
      final out = swift.file('missing.raw');
      expect(
        await swift.run(['unpack', '$folder/none.mpxf', out.path]),
        isNotNull,
      );
    });
  }, skip: SwiftChecks.skip);
}
