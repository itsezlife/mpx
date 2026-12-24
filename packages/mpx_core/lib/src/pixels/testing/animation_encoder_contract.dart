import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/edit/frame_loop.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/pipeline/cancellation_token.dart';
import 'package:mpx_core/src/pixels/animation_encoder.dart';
import 'package:mpx_core/src/pixels/pixel_image.dart';

/// What an [AnimationEncoder] contract run needs besides the encoder.
final class AnimationEncoderHarness {
  /// Creates a harness around [encoder].
  const AnimationEncoderHarness({
    required this.encoder,
    required this.unavailable,
    required this.pathOf,
    required this.write,
    required this.read,
    required this.decode,
    this.dispose,
  });

  /// The implementation under test, available.
  final AnimationEncoder encoder;

  /// The same where it has nothing to encode with.
  final AnimationEncoder unavailable;

  /// The path of a file called [name] it may write.
  final String Function(String name) pathOf;

  /// Writes a file.
  final void Function(String path, Uint8List bytes) write;

  /// The bytes of a file; null when there is none.
  final Uint8List? Function(String path) read;

  /// Reads an animation back: each frame, premultiplied RGBA, and when it is
  /// shown.
  final FutureOr<List<(Duration, PixelImage)>> Function(String path) decode;

  /// Releases what the harness made.
  final Future<void> Function()? dispose;
}

/// The contract every [AnimationEncoder] meets: the frames of their times come
/// back in place and with their transparency, the file is within its limit, and
/// what fails says why and leaves no file.
abstract final class AnimationEncoderContract {
  /// How far a byte may be off inside a flat area.
  static const int _tolerance = 14;

  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<AnimationEncoderHarness> Function() create) {
    group('AnimationEncoder contract', () {
      late AnimationEncoderHarness harness;
      late String loop;
      late String output;

      setUp(() async {
        harness = await create();
        loop = harness.pathOf('frames.mpxf');
        output = harness.pathOf('animation');
        harness.write(loop, _pack(_quarters, _quarterPixels));
      });
      tearDown(() async => harness.dispose?.call());

      Future<void> expectFailure(
        Future<EncodedAnimation> encoding,
        String code,
      ) async {
        await expectLater(
          encoding,
          throwsA(
            isA<AnimationEncodeFailed>().having(
              (error) => error.code,
              'code',
              code,
            ),
          ),
        );
        expect(harness.read(output), isNull, reason: 'a file is left');
      }

      test('the frames of their times come back, with transparency', () async {
        // The loop has five frames at 10 a second, and plays twice.
        const spec = AnimationSpec(duration: Duration(seconds: 1));
        final encoded = await harness.encoder.encodeAnimation(
          loop,
          spec: spec,
          outputPath: output,
        );
        expect(encoded.size, _quarters.size);
        expect(encoded.duration, spec.duration);
        expect(encoded.frameRate, spec.frameRate);
        expect(encoded.byteSize, harness.read(output)!.length);

        final frames = await harness.decode(output);
        expect(frames, hasLength(30));
        for (final (index, (time, picture)) in frames.indexed) {
          expect(
            (time - spec.timeOf(index)).abs(),
            lessThan(const Duration(milliseconds: 2)),
            reason: 'frame $index',
          );
          final shown = _quarters.frameAt(spec.timeOf(index));
          for (var quarter = 0; quarter < 4; quarter++) {
            _expectQuarter(picture, quarter, shown, index);
          }
        }
      });

      test('says how far it is, and that it is done', () async {
        final told = <double>[];
        await harness.encoder.encodeAnimation(
          loop,
          spec: const AnimationSpec(duration: Duration(milliseconds: 500)),
          outputPath: output,
          onProgress: told.add,
        );
        expect(told.last, 1);
        expect(told, orderedEquals(List.of(told)..sort()));
      });

      test('is no larger than its limit', () async {
        harness.write(loop, _pack(_noise, _noisePixels));
        const spec = AnimationSpec(duration: Duration(milliseconds: 500));
        final free = await harness.encoder.encodeAnimation(
          loop,
          spec: spec,
          outputPath: output,
        );
        final limit = free.byteSize ~/ 2;
        final held = await harness.encoder.encodeAnimation(
          loop,
          spec: AnimationSpec(duration: spec.duration, maxBytes: limit),
          outputPath: output,
        );
        expect(held.byteSize, lessThanOrEqualTo(limit));
        expect(harness.read(output), hasLength(held.byteSize));
        expect(await harness.decode(output), hasLength(15));
      });

      test('fails when no quality is within the limit', () async {
        await expectFailure(
          harness.encoder.encodeAnimation(
            loop,
            spec: const AnimationSpec(
              duration: Duration(seconds: 1),
              maxBytes: 100,
            ),
            outputPath: output,
          ),
          AnimationEncodeFailed.tooLarge,
        );
      });

      test('refuses a loop that is not there or is damaged', () async {
        Future<EncodedAnimation> encode(String path) =>
            harness.encoder.encodeAnimation(
              path,
              spec: const AnimationSpec(duration: Duration(seconds: 1)),
              outputPath: output,
            );
        const code = AnimationEncodeFailed.unreadableLoop;
        await expectFailure(encode(harness.pathOf('nothing')), code);

        final whole = harness.read(loop)!;
        harness.write(loop, Uint8List.sublistView(whole, 0, 20));
        await expectFailure(encode(loop), code);

        // A frame in the middle, whose first token promises more than there is.
        final damaged = Uint8List.fromList(whole);
        final place = FrameLoopIndex.read(
          whole,
          length: whole.length,
        ).placeOf(2);
        damaged.fillRange(place.start, place.end, 0xFF);
        harness.write(loop, damaged);
        await expectFailure(encode(loop), code);
      });

      test('cancelled, it ends and leaves no file', () async {
        const spec = AnimationSpec(duration: Duration(seconds: 3));
        await expectFailure(
          harness.encoder.encodeAnimation(
            loop,
            spec: spec,
            outputPath: output,
            cancellation: CancellationToken()..cancel(),
          ),
          AnimationEncodeFailed.cancelled,
        );
        final cancellation = CancellationToken();
        await expectFailure(
          harness.encoder.encodeAnimation(
            loop,
            spec: spec,
            outputPath: output,
            onProgress: (_) => cancellation.cancel(),
            cancellation: cancellation,
          ),
          AnimationEncodeFailed.cancelled,
        );
        // The next one is not disturbed.
        await harness.encoder.encodeAnimation(
          loop,
          spec: spec,
          outputPath: output,
        );
        expect(harness.read(output), isNotNull);
      });

      test('where it has nothing to encode with, it says so', () async {
        expect(harness.encoder.isAvailable, isTrue);
        expect(harness.unavailable.isAvailable, isFalse);
        await expectFailure(
          harness.unavailable.encodeAnimation(
            loop,
            spec: const AnimationSpec(duration: Duration(seconds: 1)),
            outputPath: output,
          ),
          AnimationEncodeFailed.unavailable,
        );
      });
    });
  }

  static Uint8List _pack(FrameLoop loop, Uint8List Function(int) pixelsOf) {
    final packer = FrameLoopPacker(loop);
    final frames = BytesBuilder();
    for (var index = 0; index < loop.length; index++) {
      frames.add(packer.add(pixelsOf(index)));
    }
    return (BytesBuilder()
          ..add(packer.head())
          ..add(frames.takeBytes()))
        .takeBytes();
  }

  // --- Four flat squares, one of which gets lighter -------------------------

  static const int _cell = 32;

  static final FrameLoop _quarters = FrameLoop(
    size: const MediaDimensions(_cell * 2, _cell * 2),
    period: const Duration(milliseconds: 500),
    frameRate: 10,
  );

  // Red; a grey that says which frame it is; half-transparent blue; nothing.
  static List<int> _colorOf(int quarter, int frame) => switch (quarter) {
    0 => const [200, 0, 0, 255],
    1 => [40 + frame * 45, 40 + frame * 45, 40 + frame * 45, 255],
    2 => const [0, 0, 100, 128],
    _ => const [0, 0, 0, 0],
  };

  static Uint8List _quarterPixels(int frame) {
    final MediaDimensions(:width, :height) = _quarters.size;
    final rgba = Uint8List(_quarters.bytesPerFrame);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        rgba.setAll(
          (y * width + x) * 4,
          _colorOf(y ~/ _cell * 2 + x ~/ _cell, frame),
        );
      }
    }
    return rgba;
  }

  static void _expectQuarter(
    PixelImage picture,
    int quarter,
    int shown,
    int index,
  ) {
    final x = (quarter % 2) * _cell + _cell ~/ 2;
    final y = (quarter ~/ 2) * _cell + _cell ~/ 2;
    final at = (y * picture.size.width + x) * 4;
    final color = _colorOf(quarter, shown);
    for (var channel = 0; channel < 4; channel++) {
      expect(
        picture.rgba[at + channel],
        closeTo(color[channel], _tolerance),
        reason: 'frame $index, square $quarter, channel $channel',
      );
    }
  }

  // --- What does not pack ---------------------------------------------------

  static final FrameLoop _noise = FrameLoop(
    size: const MediaDimensions(64, 64),
    period: const Duration(milliseconds: 500),
    frameRate: 30,
  );

  static Uint8List _noisePixels(int frame) {
    final random = math.Random(frame);
    final rgba = Uint8List(_noise.bytesPerFrame);
    for (var at = 0; at < rgba.length; at += 4) {
      rgba
        ..[at] = random.nextInt(256)
        ..[at + 1] = random.nextInt(256)
        ..[at + 2] = random.nextInt(256)
        ..[at + 3] = 255;
    }
    return rgba;
  }
}
