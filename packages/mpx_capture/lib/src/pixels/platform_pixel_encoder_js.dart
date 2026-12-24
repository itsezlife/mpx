import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:mpx_core/mpx_core.dart';
import 'package:web/web.dart' as web;

/// The browser's encoder.
PixelEncoder $pixelEncoder() => PlatformPixelEncoder$JS();

/// Encodes through a canvas, off the main thread where the browser has an
/// `OffscreenCanvas`. The still comes back in memory; an output path is
/// ignored.
final class PlatformPixelEncoder$JS implements PixelEncoder {
  @override
  late final Set<StillFormat> formats = {
    StillFormat.jpeg,
    StillFormat.png,
    if (_writesWebp()) StillFormat.webp,
  };

  // A browser asked for a type it cannot write gives a PNG and no error.
  static bool _writesWebp() {
    final canvas = web.HTMLCanvasElement()
      ..width = 1
      ..height = 1;
    return canvas.toDataURL('image/webp').startsWith('data:image/webp');
  }

  @override
  Future<EncodedPixels> encode(
    PixelImage pixels, {
    required StillFormat format,
    int quality = 87,
    bool alpha = false,
    String? outputPath,
  }) async {
    if (!formats.contains(format)) {
      throw const PixelEncodeFailed(PixelEncodeFailed.unsupportedFormat);
    }
    final web.Blob? blob;
    try {
      blob = await _blob(
        web.ImageData(
          pixels.straight(alpha: alpha && format.hasAlpha).toJS,
          pixels.size.width,
          pixels.size.height.toJS,
        ),
        'image/${format.name}',
        quality.clamp(0, 100) / 100,
      );
    } on Object catch (error, stackTrace) {
      Error.throwWithStackTrace(
        PixelEncodeFailed('failed', cause: error),
        stackTrace,
      );
    }
    if (blob == null || blob.type != 'image/${format.name}') {
      throw const PixelEncodeFailed('failed');
    }
    final bytes = (await blob.arrayBuffer().toDart).toDart.asUint8List();
    return EncodedPixels(
      format: format,
      size: pixels.size,
      byteSize: bytes.length,
      bytes: bytes,
    );
  }

  static Future<web.Blob?> _blob(
    web.ImageData data,
    String type,
    double quality,
  ) async {
    if (web.window.has('OffscreenCanvas')) {
      final canvas = web.OffscreenCanvas(data.width, data.height);
      (canvas.getContext('2d')! as web.OffscreenCanvasRenderingContext2D)
          .putImageData(data, 0, 0);
      return canvas
          .convertToBlob(web.ImageEncodeOptions(type: type, quality: quality))
          .toDart;
    }
    final canvas = web.HTMLCanvasElement()
      ..width = data.width
      ..height = data.height;
    (canvas.getContext('2d')! as web.CanvasRenderingContext2D).putImageData(
      data,
      0,
      0,
    );
    final done = Completer<web.Blob?>();
    // A closure, not a tear-off: toJS needs a JS-typed signature.
    // ignore: unnecessary_lambdas
    void onBlob(web.Blob? blob) => done.complete(blob);
    canvas.toBlob(onBlob.toJS, type, quality.toJS);
    return done.future;
  }
}
