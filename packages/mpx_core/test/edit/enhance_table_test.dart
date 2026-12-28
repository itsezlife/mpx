import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

/// A dim picture, brighter to the right and below, of any size.
PixelImage _ramp(int width, int height) {
  final rgba = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final across = x / width;
      final light = (20 + 100 * across * across + 60 * y / height).toInt();
      rgba
        ..fillRange((y * width + x) * 4, (y * width + x) * 4 + 3, light)
        ..[(y * width + x) * 4 + 3] = 255;
    }
  }
  return PixelImage(size: MediaDimensions(width, height), rgba: rgba);
}

PixelImage _flat(int width, int height, List<int> color) => PixelImage(
  size: MediaDimensions(width, height),
  rgba: Uint8List.fromList([
    for (var pixel = 0; pixel < width * height; pixel++) ...color,
  ]),
);

void main() {
  group('the table', () {
    test('spreads what each tile has over the whole range', () {
      final table = EnhanceTable.of(_ramp(512, 384));

      // Worked out apart from this code, over the picture at 2560 x 1920.
      for (final (tile, level, output) in const [
        (0, 10, 9),
        (0, 30, 41),
        (0, 60, 80),
        (0, 150, 161),
        (5, 30, 26),
        (5, 100, 125),
        (5, 250, 250),
        (15, 60, 44),
        (15, 100, 73),
        (15, 150, 145),
        (15, 200, 215),
      ]) {
        expect(
          table.valueOf(tile, level / 255) * 255,
          closeTo(output, 1.5),
          reason: 'tile $tile, $level',
        );
      }
    });

    test('of a reduced copy is that of the whole', () {
      final whole = EnhanceTable.of(_ramp(1024, 768)).pixels.rgba;
      final copy = EnhanceTable.of(_ramp(256, 192)).pixels.rgba;

      for (var index = 0; index < whole.length; index++) {
        expect(copy[index], closeTo(whole[index], 6), reason: '$index');
      }
    });

    test('is 256 by 16, grey and opaque, and only grows along a row', () {
      final PixelImage(:size, :rgba) = EnhanceTable.of(_ramp(64, 48)).pixels;

      expect(size, const MediaDimensions(256, 16));
      for (var index = 0; index < rgba.length; index += 4) {
        expect(rgba[index + 1], rgba[index]);
        expect(rgba[index + 2], rgba[index]);
        expect(rgba[index + 3], 255);
        if (index % 1024 != 0) {
          expect(rgba[index], greaterThanOrEqualTo(rgba[index - 4]));
        }
      }
    });

    test('a flat, a clear or a tiny picture has one too', () {
      for (final picture in [
        _flat(40, 40, [90, 40, 10, 255]),
        _flat(40, 40, [0, 0, 0, 0]),
        _flat(1, 1, [255, 255, 255, 255]),
        _flat(3, 2, [0, 0, 0, 255]),
      ]) {
        final table = EnhanceTable.of(picture);
        for (var tile = 0; tile < 16; tile++) {
          expect(table.valueOf(tile, 0), inInclusiveRange(0, 1));
          expect(table.valueOf(tile, 1), 1, reason: '$picture $tile');
        }
      }
    });
  });

  group('the formula', () {
    final table = EnhanceTable.of(_ramp(512, 384));
    List<double> at(
      (int, int, int) color,
      double u,
      double v,
      double strength,
    ) {
      final (r, g, b) = color;
      final result = EnhanceReference(
        table,
        strength,
      ).colorAt((r: r / 255, g: g / 255, b: b / 255), u, v);
      return [result.r * 255, result.g * 255, result.b * 255];
    }

    // Worked out apart from this code, of 255.
    test('in the picture, at half and in a corner', () {
      for (final (color, u, v, strength, expected) in const [
        ((200, 120, 60), 0.3, 0.6, 1.0, [227.81, 118.46, 36.45]),
        ((200, 120, 60), 0.3, 0.6, 0.5, [213.9, 119.79, 49.2]),
        ((200, 120, 60), 0.02, 0.98, 1.0, [225.5, 117.26, 36.08]),
        ((40, 60, 90), 0.3, 0.6, 1.0, [41.54, 74.78, 124.63]),
        ((40, 60, 90), 0.3, 0.6, 0.5, [41.73, 67.97, 107.31]),
        ((40, 60, 90), 0.02, 0.98, 1.0, [39.23, 70.62, 117.7]),
        ((235, 230, 220), 0.3, 0.6, 1.0, [255.0, 248.49, 235.47]),
        ((235, 230, 220), 0.3, 0.6, 0.5, [245.0, 239.27, 227.8]),
      ]) {
        expect(at(color, u, v, strength), [
          // Those numbers come from a table cut to whole levels.
          for (final channel in expected) closeTo(channel, 1.6),
        ], reason: '$color at $u, $v, $strength');
      }
    });

    test('at 0 nothing changes', () {
      expect(at((40, 60, 90), 0.4, 0.4, 0), [
        for (final channel in [40, 60, 90]) closeTo(channel, 1e-6),
      ]);
    });

    test('every hue comes back as itself', () {
      for (final color in const [
        (200, 60, 60),
        (200, 200, 60),
        (60, 200, 60),
        (60, 200, 200),
        (60, 60, 200),
        (200, 60, 200),
        (0, 0, 0),
        (255, 255, 255),
      ]) {
        final (r, g, b) = color;
        expect(at(color, 0.5, 0.5, 0), [
          for (final channel in [r, g, b]) closeTo(channel, 1e-6),
        ], reason: '$color');
      }
    });
  });
}
