import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:mpx_core/src/identity/media_descriptor.dart';

/// A still picture as plain pixels: what crosses to a platform encoder or a
/// platform model, which cannot take the engine's image.
///
/// Four bytes a pixel, red, green, blue, alpha, in sRGB; the colours are
/// premultiplied by the alpha, as the engine reads an image back and as the
/// platforms' bitmaps hold it. Rows run top to bottom with no padding.
final class PixelImage {
  /// Creates the picture over [rgba], without a copy. Throws an
  /// [ArgumentError] when its length is not four bytes for each pixel of
  /// [size].
  PixelImage({required this.size, required this.rgba}) {
    if (rgba.length != size.width * size.height * 4) {
      throw ArgumentError.value(rgba.length, 'rgba', 'Not the pixels of $size');
    }
  }

  /// Reads [image] back from the engine; [image] stays the caller's.
  static Future<PixelImage> read(ui.Image image) async {
    // The size first: the caller may dispose the image while this waits.
    final size = MediaDimensions(image.width, image.height);
    final data = await image.toByteData();
    if (data == null) throw StateError('The engine gave no pixels.');
    return PixelImage(
      size: size,
      rgba: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  }

  /// The size in pixels.
  final MediaDimensions size;

  /// The pixels.
  final Uint8List rgba;

  @override
  String toString() => 'PixelImage(${size.width} x ${size.height})';
}
