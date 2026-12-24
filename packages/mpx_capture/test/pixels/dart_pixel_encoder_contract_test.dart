import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/src/pixels/dart_pixel_encoder.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

/// The encoder of Windows and Linux runs on any host, so this is the real one.
void main() {
  PixelEncoderContract.run(() {
    final directory = Directory.systemTemp.createTempSync('mpx_pixels_');
    return PixelEncoderHarness(
      encoder: const DartPixelEncoder(),
      outputPath: '${directory.path}/still',
      readFile: (path) {
        final file = File(path);
        return file.existsSync() ? file.readAsBytesSync() : null;
      },
      dispose: () async => directory.deleteSync(recursive: true),
    );
  });

  test('a place it cannot write to fails typed', () async {
    await expectLater(
      const DartPixelEncoder().encode(
        PixelImage(size: const MediaDimensions(1, 1), rgba: Uint8List(4)),
        format: StillFormat.png,
        outputPath: '/no/such/directory/still.png',
      ),
      throwsA(
        isA<PixelEncodeFailed>().having(
          (error) => error.code,
          'code',
          PixelEncodeFailed.unwritable,
        ),
      ),
    );
  });
}
