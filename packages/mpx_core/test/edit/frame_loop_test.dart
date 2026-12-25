import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

FrameLoop _loop(int periodUs, [int rate = 30]) => FrameLoop(
  size: const MediaDimensions(4, 4),
  period: Duration(microseconds: periodUs),
  frameRate: rate,
);

// The loop of one frame of [size] whose pixels are [words].
Uint8List _roundTrip(MediaDimensions size, Uint8List pixels) {
  final packer = FrameLoopPacker(
    FrameLoop(
      size: size,
      period: const Duration(milliseconds: 1),
      frameRate: 30,
    ),
  );
  final packed = Uint8List.fromList(packer.add(pixels));
  return FrameLoopFile.read(
    Uint8List.fromList([...packer.head(), ...packed]),
  ).pixelsOf(0);
}

void main() {
  group('the frame of a time', () {
    test('there is one for each step begun in the period', () {
      for (final (period, rate, frames) in [
        (1000000, 30, 30),
        (3000000, 30, 90),
        (2017000, 30, 61),
        (2016666, 30, 60 + 1),
        (33333, 30, 1),
        (33334, 30, 1),
        (33335, 30, 2),
        (1, 30, 1),
        (1000000, 24, 24),
      ]) {
        final loop = _loop(period, rate);
        expect(loop.length, frames, reason: '$period at $rate');
      }
    });

    test('every frame is shown at its own time, rounded or not', () {
      for (final loop in [_loop(3000000), _loop(2017000), _loop(1500000, 24)]) {
        for (var i = 0; i < loop.length; i++) {
          final time = loop.timeOf(i);
          expect(loop.frameAt(time), i);
          // A container that counts in milliseconds.
          final coarse = Duration(milliseconds: time.inMilliseconds);
          if (time - coarse < const Duration(microseconds: 500)) {
            expect(loop.frameAt(coarse), i);
          }
          // The loops after it.
          expect(loop.frameAt(time + loop.period * 3), i);
        }
      }
    });

    test('never one that is not there', () {
      final random = math.Random(1);
      for (var n = 0; n < 5000; n++) {
        final loop = _loop(1 + random.nextInt(6000000), 1 + random.nextInt(59));
        final at = Duration(microseconds: random.nextInt(60000000));
        expect(loop.frameAt(at), inInclusiveRange(0, loop.length - 1));
      }
    });

    test('nothing empty or beyond the file is a loop', () {
      expect(() => _loop(0), throwsArgumentError);
      expect(() => _loop(1000, 0), throwsArgumentError);
      expect(
        () => FrameLoop(
          size: const MediaDimensions(8193, 4),
          period: const Duration(seconds: 1),
          frameRate: 30,
        ),
        throwsArgumentError,
      );
    });
  });

  group('the file', () {
    for (final sample in FrameLoopSample.values) {
      test('gives back the pixels of ${sample.name}', () {
        final file = FrameLoopFile.read(sample.file());
        expect(file.loop, sample.loop);
        for (var i = 0; i < sample.loop.length; i++) {
          expect(file.pixelsOf(i), sample.pixelsOf(i));
        }
      });
    }

    test('holds any picture: flat, noise, repeats near and far', () {
      final random = math.Random(7);
      const size = MediaDimensions(256, 128);
      const words = 256 * 128;
      final pictures = <String, int Function(int)>{
        'clear': (_) => 0,
        'noise': (_) => random.nextInt(1 << 32),
        'a run and noise': (i) => i % 700 < 500 ? 5 : random.nextInt(1 << 32),
        'pairs': (i) => (i ~/ 2) * 977,
        'a repeat just in reach': (i) => (i % 16383) * 40503,
        'a repeat just out of reach': (i) => (i % 16384) * 40503,
        'an edge': (i) => i < words - 5 ? 9 : i,
      };
      pictures.forEach((name, word) {
        final pixels = Uint32List.fromList([
          for (var i = 0; i < words; i++) word(i) & 0xFFFFFFFF,
        ]).buffer.asUint8List();
        expect(_roundTrip(size, pixels), pixels, reason: name);
      });
    });

    test('holds frames of every small size', () {
      for (var width = 1; width < 40; width++) {
        for (final flat in [true, false]) {
          final pixels = Uint8List.fromList([
            for (var i = 0; i < width * 4; i++) flat ? 7 : (i * 73) % 251,
          ]);
          expect(_roundTrip(MediaDimensions(width, 1), pixels), pixels);
        }
      }
    });

    test('takes pixels that begin inside a buffer', () {
      final pixels = FrameLoopSample.even.pixelsOf(3);
      final shifted = Uint8List(pixels.length + 1)..setAll(1, pixels);
      expect(
        _roundTrip(
          FrameLoopSample.even.loop.size,
          Uint8List.sublistView(shifted, 1),
        ),
        pixels,
      );
    });

    test('has no head before its last frame, and takes no more after it', () {
      const sample = FrameLoopSample.odd;
      final packer = FrameLoopPacker(sample.loop);
      for (var i = 0; i < sample.loop.length; i++) {
        expect(packer.head, throwsStateError);
        packer.add(sample.pixelsOf(i));
      }
      expect(packer.head().length, packer.headLength);
      expect(packer.bytes, sample.file().length);
      expect(() => packer.add(sample.pixelsOf(0)), throwsStateError);
      expect(
        () => FrameLoopPacker(sample.loop).add(Uint8List(3)),
        throwsArgumentError,
      );
    });

    test('is refused when it is damaged', () {
      FrameLoopSample.damaged().forEach((name, bytes) {
        expect(
          () => FrameLoopFile.read(bytes).pixelsOf(1),
          throwsFormatException,
          reason: name,
        );
      });
      // The head is right in these: only the frame itself tells.
      for (final name in ['short_block.mpxf', 'long_block.mpxf']) {
        final file = FrameLoopFile.read(FrameLoopSample.damaged()[name]!);
        expect(file.pixelsOf(0), FrameLoopSample.even.pixelsOf(0));
      }
    });
  });

  // For the readers of the platforms. To write them anew, after a change of
  // the form: WRITE_FRAME_LOOPS=1 flutter test test/edit/frame_loop_test.dart
  test('the files in the repository are the samples', () {
    const directory = 'test/edit/frame_loops';
    if (Platform.environment.containsKey('WRITE_FRAME_LOOPS')) {
      for (final sample in FrameLoopSample.values) {
        File('$directory/${sample.fileName}').writeAsBytesSync(sample.file());
      }
      FrameLoopSample.damaged().forEach(
        (name, bytes) => File('$directory/$name').writeAsBytesSync(bytes),
      );
    }
    for (final sample in FrameLoopSample.values) {
      final file = FrameLoopFile.read(
        File('$directory/${sample.fileName}').readAsBytesSync(),
      );
      expect(file.loop, sample.loop);
      for (var i = 0; i < sample.loop.length; i++) {
        expect(file.pixelsOf(i), sample.pixelsOf(i));
      }
    }
    for (final name in FrameLoopSample.damaged().keys) {
      expect(
        () => FrameLoopFile.read(
          File('$directory/$name').readAsBytesSync(),
        ).pixelsOf(1),
        throwsFormatException,
        reason: name,
      );
    }
  });
}
