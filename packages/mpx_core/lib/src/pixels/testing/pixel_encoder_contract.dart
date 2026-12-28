import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/edit/output_spec.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/pixels/pixel_encoder.dart';
import 'package:mpx_core/src/pixels/pixel_image.dart';

/// What a [PixelEncoder] contract run needs besides the encoder.
final class PixelEncoderHarness {
  /// Creates a harness around [encoder].
  const PixelEncoderHarness({
    required this.encoder,
    this.outputPath,
    this.readFile,
    this.decode = _decode,
    this.dispose,
  }) : assert(
         (outputPath == null) == (readFile == null),
         'A platform with files names one and reads it.',
       );

  /// The implementation under test.
  final PixelEncoder encoder;

  /// A path it may write, or null on a platform without files.
  final String? outputPath;

  /// The bytes of the file at a path; null when there is none.
  final FutureOr<Uint8List?> Function(String path)? readFile;

  /// Reads an encoded still back; the engine's own codecs by default.
  final Future<PixelImage> Function(Uint8List bytes) decode;

  /// Releases what the harness made.
  final Future<void> Function()? dispose;

  static Future<PixelImage> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        return await PixelImage.read(image);
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }
}

/// The contract every [PixelEncoder] meets: the pixels come back at their
/// size and place, alpha is kept or shown over black, a file is written where
/// one is asked for and a format it does not write is refused.
abstract final class PixelEncoderContract {
  /// How far a byte of a lossy still may be off inside a flat area.
  static const int _tolerance = 12;

  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<PixelEncoderHarness> Function() create) {
    group('PixelEncoder contract', () {
      late PixelEncoderHarness harness;

      setUp(() async => harness = await create());
      tearDown(() async => harness.dispose?.call());

      Future<PixelImage> roundTrip(
        StillFormat format, {
        required bool alpha,
      }) async {
        final encoded = await harness.encoder.encode(
          _quarters,
          format: format,
          quality: 95,
          alpha: alpha,
        );
        expect(encoded.format, format);
        expect(encoded.size, _quarters.size);
        expect(encoded.byteSize, encoded.bytes!.length);
        final decoded = await harness.decode(encoded.bytes!);
        expect(decoded.size, _quarters.size);
        return decoded;
      }

      test('writes at least JPEG and PNG', () {
        expect(
          harness.encoder.formats,
          containsAll(const [StillFormat.jpeg, StillFormat.png]),
        );
      });

      test('without alpha every format is opaque, over black', () async {
        for (final format in harness.encoder.formats) {
          final decoded = await roundTrip(format, alpha: false);
          _expectQuarter(decoded, 0, [255, 0, 0, 255], format);
          _expectQuarter(decoded, 1, [0, 255, 0, 255], format);
          _expectQuarter(decoded, 2, [0, 0, 128, 255], format);
          _expectQuarter(decoded, 3, [0, 0, 0, 255], format);
        }
      });

      test('with alpha a format that has it keeps it', () async {
        for (final format in harness.encoder.formats) {
          if (!format.hasAlpha) continue;
          final decoded = await roundTrip(format, alpha: true);
          _expectQuarter(decoded, 0, [255, 0, 0, 255], format);
          _expectQuarter(decoded, 1, [0, 255, 0, 255], format);
          _expectQuarter(decoded, 2, [0, 0, 128, 128], format);
          _expectQuarter(decoded, 3, [0, 0, 0, 0], format);
        }
      });

      test('writes a file, replacing the one that is there', () async {
        final path = harness.outputPath;
        if (path == null) return markTestSkipped('no files here');
        for (final format in const [StillFormat.png, StillFormat.jpeg]) {
          final encoded = await harness.encoder.encode(
            _quarters,
            format: format,
            quality: 95,
            outputPath: path,
          );
          final written = await harness.readFile!(path);

          expect(encoded.bytes, isNull);
          expect(encoded.byteSize, written!.length);
          final decoded = await harness.decode(written);
          _expectQuarter(decoded, 1, [0, 255, 0, 255], format);
        }
      });

      test('refuses a format it does not write and leaves no file', () async {
        final encoder = harness.encoder;
        final missing = StillFormat.values.toSet().difference(encoder.formats);
        for (final format in missing) {
          await expectLater(
            encoder.encode(
              _quarters,
              format: format,
              outputPath: harness.outputPath,
            ),
            throwsA(
              isA<PixelEncodeFailed>().having(
                (error) => error.code,
                'code',
                PixelEncodeFailed.unsupportedFormat,
              ),
            ),
          );
          expect(encoder.formatFor(format), StillFormat.png);
          if (harness.outputPath case final path?) {
            expect(await harness.readFile!(path), isNull);
          }
        }
      });
    });
  }

  static const int _cell = 32;

  // Four flat squares, so a lossy format has areas without edges to compare:
  // red, green, half-transparent blue and nothing. Wider than tall by one
  // more column of nothing, so a transposed result fails by its size.
  static final PixelImage _quarters = () {
    const size = MediaDimensions(_cell * 3, _cell * 2);
    final rgba = Uint8List(size.width * size.height * 4);
    void fill(int column, int row, List<int> color) {
      for (var y = row * _cell; y < (row + 1) * _cell; y++) {
        for (var x = column * _cell; x < (column + 1) * _cell; x++) {
          rgba.setAll((y * size.width + x) * 4, color);
        }
      }
    }

    fill(0, 0, const [255, 0, 0, 255]);
    fill(1, 0, const [0, 255, 0, 255]);
    fill(0, 1, const [0, 0, 128, 128]);
    return PixelImage(size: size, rgba: rgba);
  }();

  static void _expectQuarter(
    PixelImage decoded,
    int quarter,
    List<int> color,
    StillFormat format,
  ) {
    final x = (quarter % 2) * _cell + _cell ~/ 2;
    final y = (quarter ~/ 2) * _cell + _cell ~/ 2;
    final at = (y * decoded.size.width + x) * 4;
    for (var channel = 0; channel < 4; channel++) {
      expect(
        decoded.rgba[at + channel],
        closeTo(color[channel], _tolerance),
        reason: '${format.name}, square $quarter, channel $channel',
      );
    }
  }
}
