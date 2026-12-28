import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpx_core/src/edit/adjust_part.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/pixels/pixel_image.dart';

/// The tone curves of an [AdjustPart] as the small picture a shader looks
/// them up in, the same one for pictures and videos.
///
/// [width] entries across, one for each 8-bit level, in two rows:
///
/// | Row | Red | Green | Blue |
/// | --- | --- | --- | --- |
/// | 0 | the red curve | the green curve | the blue curve |
/// | 1 | the curve of all three | the same | the same |
///
/// Every entry is opaque: a table that kept a curve in the alpha would be
/// changed by whatever premultiplies it on its way to the GPU.
///
/// **The sampler**: linear, clamped to the edge, without mipmaps. The entry of
/// a value `v` is at `x = (v * 255 + 0.5) / 256`, and the rows are at
/// `y = 0.25` and `y = 0.75`. How the four curves are applied is
/// `ToneReference`'s (`testing.dart`).
final class ToneCurveTable {
  /// The table of [curves].
  factory ToneCurveTable.of(ToneCurves curves) {
    final rgba = Uint8List(width * height * 4);
    void column(int x, int row, double red, double green, double blue) {
      final index = (row * width + x) * 4;
      rgba[index] = (red * 255).round();
      rgba[index + 1] = (green * 255).round();
      rgba[index + 2] = (blue * 255).round();
      rgba[index + 3] = 255;
    }

    for (var x = 0; x < width; x++) {
      final value = x / (width - 1);
      final all = _output(curves.all, value);
      column(
        x,
        0,
        _output(curves.red, value),
        _output(curves.green, value),
        _output(curves.blue, value),
      );
      column(x, 1, all, all, all);
    }
    return ToneCurveTable._(
      PixelImage(size: const MediaDimensions(width, height), rgba: rgba),
    );
  }

  const ToneCurveTable._(this.pixels);

  /// How many entries a curve has.
  static const int width = 256;

  /// The rows: one for the three channels, one for the curve of all.
  static const int height = 2;

  /// The table, to be handed to the GPU as it is.
  final PixelImage pixels;

  /// What [channel]'s curve makes of [value], 0 to 1: what the sampler gives,
  /// and the line to draw for the curve.
  double valueOf(CurveChannel channel, double value) {
    final place = value.clamp(0.0, 1.0) * (width - 1);
    final left = place.floor();
    final right = math.min(left + 1, width - 1);
    final row = channel == CurveChannel.all ? 1 : 0;
    final offset = switch (channel) {
      CurveChannel.all || CurveChannel.red => 0,
      CurveChannel.green => 1,
      CurveChannel.blue => 2,
    };
    double at(int x) => pixels.rgba[(row * width + x) * 4 + offset] / 255;
    return at(left) + (at(right) - at(left)) * (place - left);
  }

  // A Catmull-Rom curve through the five levels, the outer two doubled to give
  // the ends a direction. That bends a straight line by up to 1/60 near its
  // ends, for the channels nobody touched too; with no channel touched the
  // tool is off and draws nothing.
  static double _output(ToneCurve curve, double value) {
    final levels = curve.levels;
    final last = levels.length - 1;
    final from = math.min((value * last).floor(), last - 1);
    final t = value * last - from;
    final before = levels[math.max(from - 1, 0)];
    final start = levels[from];
    final end = levels[from + 1];
    final after = levels[math.min(from + 2, last)];
    final result =
        2 * start +
        (end - before) * t +
        (2 * before - 5 * start + 4 * end - after) * t * t +
        (3 * start - before - 3 * end + after) * t * t * t;
    return (result / 2).clamp(0.0, 1.0);
  }

  @override
  String toString() => 'ToneCurveTable($width x $height)';
}
