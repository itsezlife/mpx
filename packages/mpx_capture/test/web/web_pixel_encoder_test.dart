/// The browser's encoder in a real browser:
/// `flutter test --platform chrome test/web`. The VM gate skips it
/// (`@TestOn`), and `unit_test.dart` does not import it: `package:web`
/// does not compile for the VM.
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:web/web.dart' as web;

void main() {
  PixelEncoderContract.run(
    () => const PixelEncoderHarness(
      encoder: PlatformPixelEncoder(),
      decode: _decode,
    ),
  );
}

// By the browser: the engine has no graphics in a headless test run and reads
// a JPEG back as nothing.
Future<PixelImage> _decode(Uint8List bytes) async {
  final bitmap = await web.window
      .createImageBitmap(web.Blob([bytes.toJS].toJS))
      .toDart;
  final size = MediaDimensions(bitmap.width, bitmap.height);
  final context =
      web.OffscreenCanvas(size.width, size.height).getContext('2d')!
          as web.OffscreenCanvasRenderingContext2D;
  context.drawImage(bitmap, 0, 0);
  final straight = context
      .getImageData(0, 0, size.width, size.height)
      .data
      .toDart;
  return PixelImage(
    size: size,
    rgba: Uint8List.fromList([
      for (var at = 0; at < straight.length; at++)
        at % 4 == 3
            ? straight[at]
            : straight[at] * straight[at - at % 4 + 3] ~/ 255,
    ]),
  );
}
