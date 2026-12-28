import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpx_core/src/edit/adjust_part.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/pixels/pixel_image.dart';

/// What [AdjustTool.enhance] learns from a picture: for each of 4 by 4 tiles,
/// the brightness every brightness becomes, so that each part of the picture
/// uses the whole range.
///
/// It is a picture itself, for a shader to look up: [levels] across, one row
/// a tile, row by row of the picture, grey and opaque.
///
/// **The sampler**: linear, clamped to the edge, without mipmaps. A brightness
/// `v` is at `x = (v * 255 + 0.5) / 256`, tile `t` at `y = (t + 0.5) / 16`.
/// How it is applied is `EnhanceReference`'s (`testing.dart`).
///
/// Only the share of each brightness counts, not how many pixels there are,
/// so a reduced copy of the picture gives the same table as all of it;
/// [sampleSide] is enough.
final class EnhanceTable {
  /// The table of [picture], the whole of it, before the crop.
  factory EnhanceTable.of(PixelImage picture) {
    final PixelImage(:size, :rgba) = picture;
    final counts = List.generate(tiles * tiles, (_) => Float64List(levels));
    var index = 0;
    for (var y = 0; y < size.height; y++) {
      final row = y * tiles ~/ size.height * tiles;
      for (var x = 0; x < size.width; x++, index += 4) {
        final alpha = rgba[index + 3];
        // Nothing is there to be bright.
        if (alpha == 0) continue;
        final light = math.max(
          rgba[index],
          math.max(rgba[index + 1], rgba[index + 2]),
        );
        final level = math.min(levels - 1, (light * 255 / alpha).round());
        counts[row + x * tiles ~/ size.width][level]++;
      }
    }

    final table = Uint8List(levels * tiles * tiles * 4);
    for (final (tile, count) in counts.indexed) {
      final outputs = _outputs(count);
      for (final (level, output) in outputs.indexed) {
        final at = (tile * levels + level) * 4;
        table
          ..fillRange(at, at + 3, (output * 255).round())
          ..[at + 3] = 255;
      }
    }
    return EnhanceTable._(
      PixelImage(
        size: const MediaDimensions(levels, tiles * tiles),
        rgba: table,
      ),
    );
  }

  const EnhanceTable._(this.pixels);

  /// How many tiles lie across the picture, and down it.
  static const int tiles = 4;

  /// How many entries a tile has.
  static const int levels = 256;

  /// The longer side of a copy of the picture that is large enough to learn
  /// from.
  static const int sampleSide = 512;

  /// How far above the average a brightness may count. What is cut off goes to
  /// all of them alike, which keeps a flat part from becoming noise.
  static const double _limit = 1.25;

  /// The table, to be handed to the GPU as it is.
  final PixelImage pixels;

  /// What [light], 0 to 1, becomes in [tile]: what the sampler gives.
  double valueOf(int tile, double light) {
    final place = light.clamp(0.0, 1.0) * (levels - 1);
    final left = place.floor();
    final right = math.min(left + 1, levels - 1);
    double at(int level) => pixels.rgba[(tile * levels + level) * 4] / 255;
    return at(left) + (at(right) - at(left)) * (place - left);
  }

  // The running share of the counts, from 0 at the darkest there is to 1.
  static List<double> _outputs(Float64List count) {
    final total = count.fold<double>(0, (sum, value) => sum + value);
    final limit = _limit * total / levels;
    var over = 0.0;
    for (var level = 0; level < levels; level++) {
      if (count[level] <= limit) continue;
      over += count[level] - limit;
      count[level] = limit;
    }
    final share = over / levels;
    final running = Float64List(levels);
    // The sum at the darkest brightness there is: where the range starts.
    double? first;
    var sum = 0.0;
    for (var level = 0; level < levels; level++) {
      sum += count[level] + share;
      running[level] = sum;
      if (sum > 0) first ??= sum;
    }
    final start = first ?? 0;
    final range = sum - start;
    return [
      for (final (level, value) in running.indexed)
        // A tile with nothing in it, or outside a tiny picture.
        range <= 0
            ? level / (levels - 1)
            : ((value - start) / range).clamp(0.0, 1.0),
    ];
  }

  @override
  String toString() => 'EnhanceTable($levels x ${tiles * tiles})';
}
