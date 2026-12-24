import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:mpx_core/mpx_core.dart';

/// A [PixelEncoder] in Dart, for platforms without a native side. It runs on
/// an isolate of its own, one per still.
final class DartPixelEncoder implements PixelEncoder {
  /// Creates the encoder.
  const DartPixelEncoder();

  @override
  Set<StillFormat> get formats => const {StillFormat.jpeg, StillFormat.png};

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
    final encoded = await _run((
      pixels: pixels,
      format: format,
      quality: quality,
      alpha: alpha && format.hasAlpha,
      outputPath: outputPath,
    ));
    return EncodedPixels(
      format: format,
      size: pixels.size,
      byteSize: encoded.size,
      bytes: encoded.bytes,
    );
  }

  // A function of its own: a closure made in [encode] would take that whole
  // scope along to the isolate.
  static Future<_Encoded> _run(_Request request) =>
      Isolate.run(() => _encode(request), debugName: 'mpx_capture pixels');

  static _Encoded _encode(_Request request) {
    final Uint8List bytes;
    try {
      final image = img.Image.fromBytes(
        width: request.pixels.size.width,
        height: request.pixels.size.height,
        bytes: request.pixels.straight(alpha: request.alpha).buffer,
        numChannels: 4,
      );
      bytes = switch (request.format) {
        StillFormat.jpeg => img.encodeJpg(
          image,
          quality: request.quality.clamp(1, 100),
        ),
        StillFormat.png => img.encodePng(image),
        StillFormat.webp => throw UnsupportedError('no WebP encoder'),
      };
    } on Object catch (error) {
      throw PixelEncodeFailed('failed', cause: '$error');
    }
    final path = request.outputPath;
    if (path == null) return (size: bytes.length, bytes: bytes);
    final file = File(path);
    try {
      file.writeAsBytesSync(bytes);
    } on FileSystemException catch (error) {
      try {
        if (file.existsSync()) file.deleteSync();
      } on FileSystemException {
        // The write has failed already; that is what is reported.
      }
      throw PixelEncodeFailed(PixelEncodeFailed.unwritable, cause: '$error');
    }
    return (size: bytes.length, bytes: null);
  }
}

typedef _Request = ({
  PixelImage pixels,
  StillFormat format,
  int quality,
  bool alpha,
  String? outputPath,
});

typedef _Encoded = ({int size, Uint8List? bytes});
