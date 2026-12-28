import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/color/color_space.dart';

/// The pixels of a picture as it is seen, to read colours from. A copy: what
/// is painted later is not in it.
final class ColorSamples {
  /// Creates the samples from [rgba], four bytes a pixel, row by row.
  ColorSamples({required this.width, required this.height, required this.rgba})
    : assert(rgba.length == width * height * 4, 'Four bytes for each pixel'),
      assert(width > 0 && height > 0, 'There is something to read');

  /// Reads [image], which stays the caller's.
  static Future<ColorSamples> read(ui.Image image) async {
    final data = await image.toByteData();
    if (data == null) throw StateError('The picture could not be read.');
    return ColorSamples(
      width: image.width,
      height: image.height,
      rgba: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  }

  /// Pixels across.
  final int width;

  /// Pixels down.
  final int height;

  /// The pixels.
  final Uint8List rgba;

  /// The colour of the pixel [x] across and [y] down, opaque: over black when
  /// the picture is seen through there. Outside it is the nearest one's.
  EditColor at(int x, int y) {
    final from = (y.clamp(0, height - 1) * width + x.clamp(0, width - 1)) * 4;
    // Premultiplied: what is there is what is seen over black.
    return EditColor(
      rgba[from] << 16 | rgba[from + 1] << 8 | rgba[from + 2],
    ).withAlpha(255);
  }
}
