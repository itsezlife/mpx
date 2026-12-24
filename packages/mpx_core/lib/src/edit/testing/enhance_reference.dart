import 'dart:math' as math;

import 'package:mpx_core/src/edit/adjust_part.dart';
import 'package:mpx_core/src/edit/enhance_table.dart';
import 'package:mpx_core/src/edit/testing/picture_reference.dart';

/// The formula of [AdjustTool.enhance] in Dart, for a picture and for a video.
///
/// It works on hue, saturation and value: the saturation grows by a fifth,
/// and the value becomes what the four tiles around the place make of it, a
/// tenth brighter.
final class EnhanceReference extends PictureReference {
  /// The formula with what [table] learned from the picture, at [strength],
  /// the tool's stored value.
  const EnhanceReference(this.table, this.strength);

  /// What was learned from the picture.
  final EnhanceTable table;

  /// The tool's value, 0 to 1.
  final double strength;

  @override
  ToneColor colorAt(ToneColor color, double u, double v) {
    final (:hue, :saturation, :value) = _toHsv(color);
    final lit = _lit(value, u, v);
    return _toRgb(
      hue,
      _mix(saturation, math.min(1, saturation * 1.2), strength),
      _mix(value, math.min(1, lit * 1.1), strength),
    );
  }

  // Between the middles of the four nearest tiles; past the outer middles the
  // outer tiles count alone.
  double _lit(double value, double u, double v) {
    const tiles = EnhanceTable.tiles;
    final x = (u * tiles - 0.5).clamp(0.0, tiles - 1.0);
    final y = (v * tiles - 0.5).clamp(0.0, tiles - 1.0);
    final (left, top) = (math.min(x.floor(), 2), math.min(y.floor(), 2));
    double tile(int dx, int dy) =>
        table.valueOf((top + dy) * tiles + left + dx, value);
    return _mix(
      _mix(tile(0, 0), tile(1, 0), x - left),
      _mix(tile(0, 1), tile(1, 1), x - left),
      y - top,
    );
  }

  static ({double hue, double saturation, double value}) _toHsv(
    ToneColor color,
  ) {
    final (:r, :g, :b) = color;
    final value = math.max(r, math.max(g, b));
    final range = value - math.min(r, math.min(g, b));
    if (range == 0) return (hue: 0, saturation: 0, value: value);
    final sixth = value == r
        ? (g - b) / range
        : value == g
        ? 2 + (b - r) / range
        : 4 + (r - g) / range;
    return (hue: sixth / 6 % 1, saturation: range / value, value: value);
  }

  static ToneColor _toRgb(double hue, double saturation, double value) {
    double channel(double turn) {
      final away = ((hue + turn) % 1 * 6 - 3).abs();
      return value * _mix(1, (away - 1).clamp(0.0, 1.0), saturation);
    }

    return (r: channel(0), g: channel(2 / 3), b: channel(1 / 3));
  }

  static double _mix(double from, double to, double t) =>
      from * (1 - t) + to * t;
}
