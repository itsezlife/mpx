import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpx_core/src/edit/tone_values.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/pixels/pixel_image.dart';

/// A colour of three channels, 0 to 1, not premultiplied, in sRGB.
typedef ToneColor = ({double r, double g, double b});

/// The formulas of the per-pixel tools, one method each, in Dart.
///
/// This is what they are: every shader that draws them, for a picture or for
/// a video, is written after it and compared with it. Far too slow to draw
/// with.
///
/// The order is fixed (see [colorAt]). Each tool is skipped at the value that
/// changes nothing. Colours are worked on as they are stored, without going
/// to linear light.
final class ToneReference {
  /// The formulas with [values] over a picture whose upright original is
  /// [source]: only grain asks for its size.
  ToneReference(this.values, {required MediaDimensions source})
    : _cells = ToneValues.grainCells(source);

  /// The values of the tools.
  final ToneValues values;

  final ({double x, double y}) _cells;

  /// What [color] becomes at [u], [v]: its place in the picture before the
  /// crop, 0 to 1 from the left and the top.
  ToneColor colorAt(ToneColor color, double u, double v) {
    var result = _shadowsHighlights(color);
    result = _contrast(result);
    result = _fade(result);
    result = _saturation(result);
    result = _shadowsTint(result);
    result = _highlightsTint(result);
    result = _exposure(result);
    result = _warmth(result);
    result = _grain(result, u, v);
    result = _vignette(result, u, v);
    return _map(result, _unit);
  }

  /// [image], the whole picture before the crop, with the tools applied;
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

  // Lifts the dark and lowers the light by one factor for the three channels,
  // so the hue stays; the far ends then go on to black and to white.
  ToneColor _shadowsHighlights(ToneColor color) {
    final (shadows, highlights) = (values.shadows, values.highlights);
    if (shadows == 1 && highlights == 1) return color;
    final light = (color.r + color.g + color.b) * 0.3;
    final dark = 1 - light;
    final lift =
        (math.pow(light, 1 / shadows) -
                0.76 * math.pow(light, 2 / shadows) -
                light)
            .clamp(0, 1);
    final lower =
        (1 -
                math.pow(dark, 1 / (2 - highlights)) +
                0.8 * math.pow(dark, 2 / (2 - highlights)) -
                light)
            .clamp(-1, 0);
    // Black has no hue to scale.
    final scale = light > 0 ? (light + lift + lower) / light : 1;
    final steep = (light - 0.5) * 1.5 + 0.5;
    final white = steep * steep * steep * math.max(0, highlights - 1);
    final black =
        (1 - steep) * (1 - steep) * (1 - steep) * math.max(0, 1 - shadows);
    return _map(
      color,
      (c) => _mix(_mix(c * scale, 1, white.toDouble()), 0, black.toDouble()),
    );
  }

  ToneColor _contrast(ToneColor color) =>
      _map(color, (c) => _unit((c - 0.5) * values.contrast + 0.5));

  ToneColor _fade(ToneColor color) => _map(
    color,
    (c) =>
        c +
        (-0.9772 * c * c * c + 1.708 * c * c - 1.0603 * c + 0.2878) *
            values.fade,
  );

  ToneColor _saturation(ToneColor color) {
    final grey = color.r * 0.2126 + color.g * 0.7152 + color.b * 0.0722;
    return _map(color, (c) => _unit(_mix(grey, c, values.saturation)));
  }

  ToneColor _shadowsTint(ToneColor color) =>
      _tint(color, values.shadowsTint, (c, tint) => _mix(c, _raised(c), tint));

  ToneColor _highlightsTint(ToneColor color) => _tint(
    color,
    values.highlightsTint,
    (c, tint) => _mix(c, 1 - _raised(1 - c), 1 - tint),
  );

  ToneColor _tint(
    ToneColor color,
    ToneTint tint,
    double Function(double channel, double tint) tinted,
  ) {
    if (tint.amount == 0) return color;
    double channel(double c, double tint, double amount) =>
        _unit(_mix(c, tinted(c, tint), amount));
    return (
      r: channel(color.r, tint.red, tint.amount),
      g: channel(color.g, tint.green, tint.amount),
      b: channel(color.b, tint.blue, tint.amount),
    );
  }

  static double _raised(double c) =>
      -0.003671 * c * c * c + 0.3842 * c * c + 0.3764 * c + 0.2515;

  ToneColor _exposure(ToneColor color) {
    if (values.exposure == 0) return color;
    final strength = 1 + values.exposure.abs() * 1.045;
    final power = values.exposure > 0 ? strength : 1 / strength;
    return _map(color, (c) => 1 - math.pow(1 - c, power).toDouble());
  }

  // Moves brightness and both colour differences, most in the middle tones.
  ToneColor _warmth(ToneColor color) {
    if (values.warmth == 0) return color;
    final light = _light(color);
    final amount = 0.375 * values.warmth * math.sin(light * math.pi);
    final (y, u, v) = values.warmth > 0
        ? (0.1765, -0.1255, 0.0902)
        : (-0.0588, -0.1569, 0.1255);
    final luma = light + amount * y;
    final blue = (color.b - light) / 1.772 + amount * u;
    final red = (color.r - light) / 1.402 + amount * v;
    return _map((
      r: luma + 1.402 * red,
      g: luma - 0.299 * 1.402 / 0.587 * red - 0.114 * 1.772 / 0.587 * blue,
      b: luma + 1.772 * blue,
    ), _unit);
  }

  ToneColor _grain(ToneColor color, double u, double v) {
    if (values.grain == 0) return color;
    final light = _light(color);
    // Full in the dark, gone in white.
    final cover = math.pow(light + 1 - _smooth(light / 0.2), 4);
    final amount = _noiseAt(u, v) * (1 - cover.toDouble()) * values.grain;
    return _map(color, (c) => _unit(c + amount));
  }

  // Gradient noise over a grid of cells, turned so that its rows do not lie
  // along the picture's.
  double _noiseAt(double u, double v) {
    const angle = 1.425;
    final (cos, sin) = (math.cos(angle), math.sin(angle));
    final (x, y) = (u - 0.5, v - 0.5);
    final px = (x * cos - y * sin + 0.5) * _cells.x;
    final py = (y * cos + x * sin + 0.5) * _cells.y;
    final (cx, cy) = (px.floorToDouble(), py.floorToDouble());
    final (fx, fy) = (px - cx, py - cy);
    double corner(int dx, int dy) => _slope(cx + dx, cy + dy, fx - dx, fy - dy);
    final (tx, ty) = (_ease(fx), _ease(fy));
    return _mix(
      _mix(corner(0, 0), corner(1, 0), tx),
      _mix(corner(0, 1), corner(1, 1), tx),
      ty,
    );
  }

  // A cell corner's own gradient, each component from -5 to 3, along the way
  // from it. The numbers stay whole and small enough for a 32-bit float, so
  // every GPU gets the same grain.
  static double _slope(double cx, double cy, double dx, double dy) {
    final block = _blockOf(cx) + 17 * _blockOf(cy);
    final column = _shuffle(_mod(_shuffle(_mod(block)) + _mod(cx)));
    final hash = _shuffle(_mod(column + _mod(cy)));
    final gx = hash / 289 * 8 - 5;
    final gy = _shuffle(hash) / 289 * 8 - 5;
    return gx * dx + gy * dy;
  }

  // The noise would repeat every 289 cells; the block it is in tells the
  // repeats apart.
  static double _blockOf(double cell) => ((cell + 0.5) / 289).floorToDouble();

  // A whole number's remainder of 289. The quotient of a 32-bit float may
  // land on the wrong side of a whole number; the steps put that right.
  static double _mod(double x) {
    final rest = x - 289 * (x / 289).floorToDouble();
    if (rest < 0) return rest + 289;
    return rest >= 289 ? rest - 289 : rest;
  }

  static double _shuffle(double x) => _mod((34 * x + 1) * x);

  static double _ease(double t) => t * t * t * (t * (t * 6 - 15) + 10);

  // Darkens from a third of the way to the corners on; an ellipse on a
  // picture that is not square.
  ToneColor _vignette(ToneColor color, double u, double v) {
    if (values.vignette == 0) return color;
    final (x, y) = (u - 0.5, v - 0.5);
    final far = math.sqrt((x * x + y * y) / 0.5) * 0.7;
    const power = 1 / (1 - 0.62);
    final curve = far > 0.5
        ? 1 - math.pow(2 - 2 * far, power) * 0.5
        : math.pow(2 * far, power) * 0.5;
    final amount = curve * values.vignette * 0.645;
    return _map(
      color,
      (c) => math.pow(c, 1 / (1 - amount)).toDouble() * (1 - amount * amount),
    );
  }

  static double _light(ToneColor color) =>
      color.r * 0.299 + color.g * 0.587 + color.b * 0.114;

  static ToneColor _map(ToneColor color, double Function(double) change) =>
      (r: change(color.r), g: change(color.g), b: change(color.b));

  static double _mix(double from, double to, double t) =>
      from * (1 - t) + to * t;

  static double _unit(double value) => value.clamp(0, 1).toDouble();

  static double _smooth(double t) {
    final inside = _unit(t);
    return inside * inside * (3 - 2 * inside);
  }
}
