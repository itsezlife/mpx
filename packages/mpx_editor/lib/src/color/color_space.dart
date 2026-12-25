import 'dart:math' as math;
import 'dart:ui';

import 'package:mpx_core/mpx_core.dart';

/// The picker's table of colours: a row of greys, then every hue from dark to
/// light.
abstract final class ColorGrid {
  /// How many colours are beside each other.
  static const int columns = 12;

  /// How many are above each other.
  static const int rows = 10;

  static const List<int> _hues = [
    0x00A1D8,
    0x0060FD,
    0x4C1FB7,
    0x982BBC,
    0xB82C5D,
    0xFD3E12,
    0xFF6900,
    0xFDAB00,
    0xFCC700,
    0xFCFA43,
    0xD9EB37,
    0x76BA3F,
  ];

  /// The opaque colour in [row] and [column], from the upper left.
  static EditColor colorAt(int row, int column) {
    assert(row >= 0 && row < rows, 'No such row');
    assert(column >= 0 && column < columns, 'No such column');
    if (row == 0) {
      return _mix(0xFFFFFF, 0x000000, column / (columns - 1));
    }
    final hue = _hues[column];
    return row < 6
        ? _mix(hue, 0x000000, (5 - row) / 8)
        : _mix(hue, 0xFFFFFF, 0.5 - (9 - row) / 10);
  }

  /// Where [color] is, whatever its alpha; null when it is not in the table.
  static ({int row, int column})? cellOf(EditColor color) {
    for (var row = 0; row < rows; row++) {
      for (var column = 0; column < columns; column++) {
        if (colorAt(row, column) == color.opaque) {
          return (row: row, column: column);
        }
      }
    }
    return null;
  }

  static EditColor _mix(int from, int to, double t) => EditColor(
    Color.lerp(Color(0xFF000000 | from), Color(0xFF000000 | to), t)!.toARGB32(),
  );
}

/// The picker's map of colours: the hue goes from the top to the bottom, white
/// comes in from the left and black from the right.
abstract final class ColorSpectrum {
  /// How far white and black reach in, as a part of the width.
  static const double fade = 0.22;

  /// The opaque colour at [place], 0 to 1 across and down.
  static EditColor colorAt(Offset place) {
    final x = place.dx.clamp(0.0, 1.0);
    // The last hue is the first one again.
    final hue = place.dy.clamp(0.0, 1.0) * 360 % 360;
    final saturation = math.min(1, x / fade).toDouble();
    final value = math.min(1, (1 - x) / fade).toDouble();
    return EditColor(
      _color(hue: hue, saturation: saturation, value: value).toARGB32(),
    );
  }

  /// The place whose colour is nearest to [color]; one that is both pale and
  /// dark is on the map only nearly.
  static Offset placeOf(EditColor color) {
    final (:hue, :saturation, :value) = _parts(color);
    final x = switch (saturation - value) {
      0 when value == 1 => 0.5,
      > 0 => 1 - value * fade,
      _ => saturation * fade,
    };
    return Offset(x, hue / 360);
  }

  static Color _color({
    required double hue,
    required double saturation,
    required double value,
  }) {
    double part(double shift) {
      final k = (shift + hue / 60) % 6;
      return value - value * saturation * math.min(k, 4 - k).clamp(0, 1);
    }

    return Color.from(alpha: 1, red: part(5), green: part(3), blue: part(1));
  }

  static ({double hue, double saturation, double value}) _parts(
    EditColor color,
  ) {
    final Color(:r, :g, :b) = Color(color.argb);
    final most = math.max(r, math.max(g, b));
    final span = most - math.min(r, math.min(g, b));
    final hue = switch (span) {
      0 => 0.0,
      _ when most == r => 60 * ((g - b) / span % 6),
      _ when most == g => 60 * ((b - r) / span + 2),
      _ => 60 * ((r - g) / span + 4),
    };
    return (
      hue: hue % 360,
      // Black is no pale colour.
      saturation: most == 0 ? 1 : span / most,
      value: most,
    );
  }
}

/// A colour's own rules.
extension ColorSense on EditColor {
  /// The alpha, 0 to 255.
  int get alpha => argb >>> 24;

  /// This colour with [alpha], 0 to 255.
  EditColor withAlpha(int alpha) =>
      EditColor(argb & 0x00FFFFFF | alpha.clamp(0, 255) << 24);

  /// How bright it looks, 0 to 1: what is drawn over a bright one is dark.
  double get brightness =>
      ((argb >> 16 & 0xFF) * 0.299 +
          (argb >> 8 & 0xFF) * 0.587 +
          (argb & 0xFF) * 0.114) /
      255;
}
