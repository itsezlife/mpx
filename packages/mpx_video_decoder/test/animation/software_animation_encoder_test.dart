import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_video_decoder/mpx_video_decoder.dart';
import 'package:mpx_video_decoder/src/animation/ffi/mpx_animation_symbols.dart';
import 'package:mpx_video_decoder/src/animation/quality_search.dart';

/// Reads an animation back with the package's own decoder.
List<(Duration, PixelImage)> _decode(String path, MediaDimensions size) {
  final binding = NativeVideoBinding.probe();
  final opened =
      binding.open(
            VideoSource.file(path),
            width: size.width,
            height: size.height,
          )
          as VideoOpened;
  expect(opened.info.hasAlpha, isTrue);
  final length = size.width * size.height * 4;
  final memory = calloc<Uint8>(length);
  try {
    final frames = <(Duration, PixelImage)>[];
    while (true) {
      final result = binding.nextFrame(
        opened.handle,
        target: memory,
        strideBytes: size.width * 4,
      );
      if (result.status != VideoFrameStatus.frame) {
        expect(result.status, VideoFrameStatus.endOfStream);
        return frames;
      }
      final rgba = Uint8List.fromList(memory.asTypedList(length));
      for (var at = 0; at < length; at += 4) {
        final blue = rgba[at];
        rgba[at] = rgba[at + 2];
        rgba[at + 2] = blue;
      }
      frames.add((
        Duration(milliseconds: result.ptsMs),
        PixelImage(size: size, rgba: rgba),
      ));
    }
  } finally {
    calloc.free(memory);
    binding.close();
  }
}

void main() {
  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('animation_'));
  tearDown(() => directory.deleteSync(recursive: true));

  final encoder = SoftwareAnimationEncoder();
  final skip = !encoder.isAvailable
      ? 'no animation encoder in this checkout: '
            'native/encoder/build.sh builds it'
      : NativeVideoBinding.probe().isAvailable
      ? false
      : 'no video library to read it back with';

  test('the numbers are those of the header', () {
    final header = File('native/include/mpx_animation.h').readAsStringSync();
    int valueOf(String name) => int.parse(
      RegExp('MPX_ANIMATION_$name = (-?\\d+)').firstMatch(header)!.group(1)!,
    );
    expect(MpxAnimationAbi.expectedVersion, valueOf('ABI_VERSION'));
    expect(MpxAnimationAbi.ok, valueOf('OK'));
    expect(MpxAnimationAbi.invalidArgument, valueOf('INVALID_ARGUMENT'));
    expect(MpxAnimationAbi.outOfOrder, valueOf('OUT_OF_ORDER'));
    expect(MpxAnimationAbi.internal, valueOf('INTERNAL'));
    expect(MpxAnimationAbi.maxEdge, valueOf('MAX_EDGE'));
    expect(MpxAnimationAbi.maxFrames, valueOf('MAX_FRAMES'));
    expect(MpxAnimationAbi.maxFrameRate, valueOf('MAX_FRAME_RATE'));
    expect(MpxAnimationAbi.look, valueOf('LOOK'));
    expect(
      QualitySearch.finest,
      greaterThanOrEqualTo(MpxAnimationAbi.bestQuality),
    );
    expect(QualitySearch.worst, MpxAnimationAbi.worstQuality);
    expect(MpxAnimationAbi.bestQuality, valueOf('BEST_QUALITY'));
    expect(MpxAnimationAbi.worstQuality, valueOf('WORST_QUALITY'));
  });

  test('without the library it says so and makes nothing', () async {
    final none = SoftwareAnimationEncoder.probing(() => false);
    expect(none.isAvailable, isFalse);
    await expectLater(
      none.encodeAnimation(
        '${directory.path}/frames',
        spec: const AnimationSpec(duration: Duration(seconds: 1)),
        outputPath: '${directory.path}/out',
      ),
      throwsA(
        isA<AnimationEncodeFailed>().having(
          (error) => error.code,
          'code',
          AnimationEncodeFailed.unavailable,
        ),
      ),
    );
    expect(directory.listSync(), isEmpty);
  });

  group('with the library', skip: skip, () {
    AnimationEncoderContract.run(() {
      final files = Directory('${directory.path}/contract')..createSync();
      return AnimationEncoderHarness(
        encoder: encoder,
        unavailable: SoftwareAnimationEncoder.probing(() => false),
        pathOf: (name) => '${files.path}/$name',
        write: (path, bytes) => File(path).writeAsBytesSync(bytes),
        read: (path) =>
            File(path).existsSync() ? File(path).readAsBytesSync() : null,
        decode: (path) => _decode(path, const MediaDimensions(64, 64)),
        dispose: () async => expect(
          files.listSync().where((file) => file.path.endsWith('.part')),
          isEmpty,
          reason: 'half a file is left',
        ),
      );
    });

    // A soft disc that wanders over nothing, its colour turning, over a
    // striped one that stands: edges, half-transparency, detail.
    Uint8List sticker(FrameLoop loop, int index) {
      final MediaDimensions(:width, :height) = loop.size;
      final rgba = Uint8List(loop.bytesPerFrame);
      final angle = index / loop.length * 2 * math.pi;
      final cx = width * (0.5 + 0.2 * math.cos(angle));
      final cy = height * (0.5 + 0.2 * math.sin(angle));
      final radius = width * 0.25;
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final stands =
              (radius * 1.5 -
                      math.sqrt(
                        math.pow(x - width / 2, 2) +
                            math.pow(y - height / 2, 2),
                      ))
                  .clamp(0, 1);
          final stripe = (x + y) % 32 < 16 ? 230 : 60;
          final over =
              ((radius - math.sqrt(math.pow(x - cx, 2) + math.pow(y - cy, 2))) /
                      20)
                  .clamp(0, 1) *
              0.8;
          final at = (y * width + x) * 4;
          int mixed(num top, num below) =>
              (top * over + below * stands * (1 - over)).round();
          rgba
            ..[at] = mixed(255, stripe)
            ..[at + 1] = mixed(128 + 100 * math.sin(angle), stripe)
            ..[at + 2] = mixed(40, 90)
            ..[at + 3] = mixed(255, 255);
        }
      }
      return rgba;
    }

    String write(FrameLoop loop) {
      final packer = FrameLoopPacker(loop);
      final frames = BytesBuilder();
      for (var i = 0; i < loop.length; i++) {
        frames.add(packer.add(sticker(loop, i)));
      }
      final path = '${directory.path}/frames';
      File(path).writeAsBytesSync([...packer.head(), ...frames.takeBytes()]);
      return path;
    }

    test('three seconds of 512 fit a sticker, and look as they did', () async {
      final loop = FrameLoop(
        size: const MediaDimensions(512, 512),
        period: const Duration(seconds: 3),
        frameRate: 30,
      );
      final path = write(loop);
      final output = '${directory.path}/sticker.webm';
      final watch = Stopwatch()..start();
      final encoded = await encoder.encodeAnimation(
        path,
        spec: const AnimationSpec(
          duration: Duration(seconds: 3),
          maxBytes: 255 * 1024,
        ),
        outputPath: output,
      );
      watch.stop();
      expect(encoded.byteSize, File(output).lengthSync());
      expect(encoded.byteSize, lessThanOrEqualTo(255 * 1024));

      final frames = _decode(output, loop.size);
      expect(frames, hasLength(90));
      var colour = 0;
      var alpha = 0;
      for (var index = 0; index < 90; index += 15) {
        final want = sticker(loop, index);
        final got = frames[index].$2.rgba;
        for (var at = 0; at < want.length; at++) {
          final off = (want[at] - got[at]).abs();
          at % 4 == 3 ? alpha += off : colour += off;
        }
      }
      const pixels = 512 * 512 * 6;
      printOnFailure('$encoded in ${watch.elapsedMilliseconds} ms');
      expect(colour / pixels / 3, lessThan(4));
      expect(alpha / pixels, lessThan(1));
    });

    test('an odd size and an odd length', () async {
      final loop = FrameLoop(
        size: const MediaDimensions(131, 77),
        period: const Duration(milliseconds: 217),
        frameRate: 30,
      );
      final output = '${directory.path}/odd.webm';
      await encoder.encodeAnimation(
        write(loop),
        spec: const AnimationSpec(duration: Duration(milliseconds: 810)),
        outputPath: output,
      );
      expect(_decode(output, loop.size), hasLength(25));
    });

    test('what it does not take is refused by its code', () async {
      final loop = FrameLoop(
        size: const MediaDimensions(16, 16),
        period: const Duration(milliseconds: 100),
        frameRate: 30,
      );
      final path = write(loop);
      final recorder = RecordingDiagnostics.install();
      Future<void> expectCode(
        String code, {
        Duration duration = const Duration(milliseconds: 100),
        String output = 'out',
      }) => expectLater(
        encoder.encodeAnimation(
          path,
          spec: AnimationSpec(duration: duration),
          outputPath: '${directory.path}/$output',
        ),
        throwsA(
          isA<AnimationEncodeFailed>().having((e) => e.code, 'code', code),
        ),
      );
      await expectCode(
        AnimationEncodeFailed.unsupported,
        duration: const Duration(minutes: 1),
      );
      await expectCode(AnimationEncodeFailed.unwritable, output: 'nowhere/out');
      expect(
        [for (final event in recorder.events) (event.op, event.fields['code'])],
        [
          (
            VideoDecodeOp.animationNotEncoded,
            AnimationEncodeFailed.unsupported,
          ),
          (VideoDecodeOp.animationNotEncoded, AnimationEncodeFailed.unwritable),
        ],
      );
    });
  });
}
