import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/pixels/pixel_image.dart';

/// A colour of three channels, 0 to 1, not premultiplied, in sRGB.
typedef ToneColor = ({double r, double g, double b});

/// A tool's formula in Dart: what a shader that draws it is written after and
/// compared with. Far too slow to draw with.
abstract base class PictureReference {
  /// For subclasses.
  const PictureReference();

  /// What [color] becomes at [u], [v]: its place in the picture before the
  /// crop, 0 to 1 from the left and the top.
  ToneColor colorAt(ToneColor color, double u, double v);

  /// [image], the whole picture before the crop, with the formula applied;
  /// alpha stays.
  PixelImage apply(PixelImage image) {
    final MediaDimensions(:width, :height) = image.size;
    final from = image.rgba;
    final to = Uint8List(from.length);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final index = (y * width + x) * 4;
        final alpha = from[index + 3];
        if (alpha == 0) continue;
        double channel(int offset) =>
            math.min(1, from[index + offset] / alpha).toDouble();
        final color = colorAt(
          (r: channel(0), g: channel(1), b: channel(2)),
          (x + 0.5) / width,
          (y + 0.5) / height,
        );
        to[index] = (color.r * alpha).round();
        to[index + 1] = (color.g * alpha).round();
        to[index + 2] = (color.b * alpha).round();
        to[index + 3] = alpha;
      }
    }
    return PixelImage(size: image.size, rgba: to);
  }
}
