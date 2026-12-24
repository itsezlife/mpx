import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

/// The platform's still encoder against the shared contract, on a real
/// device.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  PixelEncoderContract.run(() {
    final directory = Directory.systemTemp.createTempSync('mpx_pixels_');
    return PixelEncoderHarness(
      encoder: const PlatformPixelEncoder(),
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
      const PlatformPixelEncoder().encode(
        PixelImage(size: const MediaDimensions(1, 1), rgba: Uint8List(4)),
        format: StillFormat.png,
        outputPath: '${Directory.systemTemp.path}/no/such/still.png',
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

  test('a large still encodes to a file', () async {
    const size = MediaDimensions(2560, 1920);
    final rgba = Uint8List(size.width * size.height * 4);
    for (var at = 0; at < rgba.length; at++) {
      rgba[at] = at % 4 == 3 ? 255 : (at ~/ 4 * (at % 4 + 1)) >> 6 & 255;
    }
    final directory = Directory.systemTemp.createTempSync('mpx_pixels_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final watch = Stopwatch()..start();

    final encoded = await const PlatformPixelEncoder().encode(
      PixelImage(size: size, rgba: rgba),
      format: StillFormat.jpeg,
      outputPath: '${directory.path}/large.jpg',
    );

    // A number to look at, not a gate: a debug build measures nothing.
    // ignore: avoid_print
    print('2560 x 1920 JPEG: ${watch.elapsedMilliseconds} ms');
    expect(encoded.byteSize, File('${directory.path}/large.jpg').lengthSync());
  });
}
