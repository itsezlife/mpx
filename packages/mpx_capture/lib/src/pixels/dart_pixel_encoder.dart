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
      width: pixels.size.width,
      height: pixels.size.height,
      rgba: pixels.rgba,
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
        width: request.width,
        height: request.height,
        bytes: _straight(request.rgba, alpha: request.alpha).buffer,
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

  // Encoders take colours without the alpha multiplied in. Opaque, the
  // multiplied ones are already what shows over black.
  static Uint8List _straight(Uint8List rgba, {required bool alpha}) {
    final straight = Uint8List.fromList(rgba);
    for (var at = 0; at < straight.length; at += 4) {
      final a = straight[at + 3];
      if (a == 255) continue;
      if (!alpha) {
        straight[at + 3] = 255;
      } else if (a != 0) {
        for (var channel = at; channel < at + 3; channel++) {
          final value = (straight[channel] * 255 + a ~/ 2) ~/ a;
          straight[channel] = value > 255 ? 255 : value;
        }
      }
    }
    return straight;
  }
}

typedef _Request = ({
  int width,
  int height,
  Uint8List rgba,
  StillFormat format,
  int quality,
  bool alpha,
  String? outputPath,
});

typedef _Encoded = ({int size, Uint8List? bytes});
