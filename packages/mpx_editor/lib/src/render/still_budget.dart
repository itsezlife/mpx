import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/edit_render_failed.dart';
import 'package:mpx_editor/src/render/render_content.dart';

/// Encodes a still to no more than a limit of bytes.
///
/// What gives way, in this order, and no more than it takes:
///
/// | | JPEG, WebP | PNG |
/// | --- | --- | --- |
/// | first | the quality, down to [leastQuality] | the colours: 256 values a channel down to [leastValues]; the alpha stays whole |
/// | last | the size, its shape kept, down to [leastSide] | the same |
///
/// The size goes last because who receives a still may insist on it. Past all
/// of it the still fails with [EditRenderFailed.tooLarge].
///
/// Every try is in memory: a file is written once, by the one that fits.
final class StillBudget {
  /// Creates the budget of a still that [encoder] writes as [output] says.
  const StillBudget({
    required this.maxBytes,
    required this.encoder,
    required this.output,
  });

  /// The least quality a lossy still is taken down to.
  static const int leastQuality = 40;

  /// The fewest values a channel of a PNG is taken down to.
  static int get leastValues => _values.last;

  // Even steps for the eye and for the bytes; not only powers of two, or half
  // of the budget would stay unused.
  static const List<int> _values = [
    256, 128, 96, 64, 48, 32, 24, 16, 12, 10, 8, 7, 6, //
  ];

  /// The least a still's longer side is taken down to, in pixels.
  static const int leastSide = 64;

  /// The most bytes of the file.
  final int maxBytes;

  /// What writes it.
  final PixelEncoder encoder;

  /// The still that is wanted.
  final OutputSpec output;

  /// The best encoding of [pixels] within the budget, at [outputPath] or in
  /// memory. [redraw] gives the same picture at a smaller size.
  ///
  /// [check] is called before each try: it throws when the still is given up.
  Future<EncodedPixels> encode(
    PixelImage pixels, {
    required Future<PixelImage> Function(MediaDimensions size) redraw,
    required void Function() check,
    String? outputPath,
  }) async {
    final levels = _levels;
    var image = pixels;
    while (true) {
      Future<EncodedPixels> encode(int level, {String? path}) {
        check();
        final _Level(:quality, :values) = levels[level];
        return encoder.encode(
          values == 256 ? image : _coarser(image, values),
          format: _format,
          quality: quality,
          alpha: output.alpha,
          outputPath: path,
        );
      }

      EncodedPixels? best;
      var bestLevel = 0;
      final whole = await encode(0);
      var least = whole.byteSize;
      if (whole.byteSize <= maxBytes) {
        best = whole;
      } else if (levels.length > 1) {
        // Between one that is too large and one that fits, if any does.
        var (large, fits) = (0, levels.length - 1);
        final last = await encode(fits);
        least = math.min(least, last.byteSize);
        if (last.byteSize <= maxBytes) {
          (best, bestLevel) = (last, fits);
          while (fits - large > 1) {
            final middle = (large + fits) ~/ 2;
            final tried = await encode(middle);
            if (tried.byteSize <= maxBytes) {
              (best, bestLevel, fits) = (tried, middle, middle);
            } else {
              large = middle;
            }
          }
        }
      }
      if (best != null) {
        return outputPath == null
            ? best
            : await encode(bestLevel, path: outputPath);
      }

      final MediaDimensions(:width, :height) = image.size;
      if (math.max(width, height) <= leastSide) {
        throw const EditRenderFailed(EditRenderFailed.tooLarge);
      }
      // Bytes go with the area, a little slower in a smaller picture.
      final factor = math.min(0.9, math.sqrt(maxBytes / least) * 0.97);
      final side = math.max(
        leastSide,
        (math.max(width, height) * factor).floor(),
      );
      check();
      image = await redraw(image.size.within(side));
    }
  }

  StillFormat get _format => encoder.formatFor(output.format);

  // From what is wanted to the least that is taken.
  List<_Level> get _levels => switch (_format) {
    StillFormat.png => [
      for (final values in _values)
        _Level(quality: output.quality, values: values),
    ],
    StillFormat.jpeg || StillFormat.webp => [
      _Level(quality: output.quality),
      for (var quality = output.quality - 1; quality >= leastQuality; quality--)
        _Level(quality: quality),
    ],
  };

  // [image] with [values] a channel: runs of one colour, which a PNG packs
  // well. Colours are premultiplied, so none may come out over its alpha.
  static PixelImage _coarser(PixelImage image, int values) {
    final steps = values - 1;
    final nearest = Uint8List.fromList([
      for (var value = 0; value < 256; value++)
        ((value * steps / 255).round() * 255 / steps).round(),
    ]);
    final rgba = Uint8List.fromList(image.rgba);
    for (var at = 0; at < rgba.length; at += 4) {
      final alpha = rgba[at + 3];
      for (var channel = at; channel < at + 3; channel++) {
        rgba[channel] = math.min(nearest[rgba[channel]], alpha);
      }
    }
    return PixelImage(size: image.size, rgba: rgba);
  }
}

/// How much detail a try keeps.
final class _Level {
  const _Level({required this.quality, this.values = 256});

  final int quality;
  final int values;
}
