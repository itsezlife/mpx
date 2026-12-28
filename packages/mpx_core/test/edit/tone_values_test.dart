import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

const _source = MediaDimensions(4000, 3000);

// Three colours to try a formula on: a warm middle tone, a cold dark one and
// a light one.
const _warm = (200, 120, 60);
const _dark = (40, 60, 90);
const _pale = (235, 230, 220);

typedef _Rgb = (num, num, num);

AdjustPart _tool(AdjustTool tool, double value) =>
    AdjustPart(values: {tool: value});

AdjustPart _tint(AdjustTintRange range, int color, double intensity) =>
    AdjustPart(
      tints: {range: AdjustTint(EditColor(color), intensity: intensity)},
    );

_Rgb _at(AdjustPart part, _Rgb color, {double u = 0.5, double v = 0.5}) {
  final (r, g, b) = color;
  final result = ToneReference(
    ToneValues.of(part),
    source: _source,
  ).colorAt((r: r / 255, g: g / 255, b: b / 255), u, v);
  return (result.r * 255, result.g * 255, result.b * 255);
}

void _expect(_Rgb actual, _Rgb expected, String reason) {
  final (r, g, b) = actual;
  final (er, eg, eb) = expected;
  expect(
    [r, g, b],
    [
      for (final channel in [er, eg, eb]) closeTo(channel, 0.02),
    ],
    reason: reason,
  );
}

void main() {
  group('the number of a stored value', () {
    // Tool, its number, and that at -1, -0.5, 0, 0.5 and 1.
    final table = <(AdjustTool, double Function(ToneValues), List<double>)>[
      (AdjustTool.exposure, (v) => v.exposure, [-1, -0.5, 0, 0.5, 1]),
      (AdjustTool.contrast, (v) => v.contrast, [0.7, 0.85, 1, 1.15, 1.3]),
      (AdjustTool.saturation, (v) => v.saturation, [0, 0.5, 1, 1.525, 2.05]),
      (AdjustTool.warmth, (v) => v.warmth, [-1, -0.5, 0, 0.5, 1]),
      (AdjustTool.fade, (v) => v.fade, [0, 0, 0, 0.5, 1]),
      (
        AdjustTool.highlights,
        (v) => v.highlights,
        [0.25, 0.625, 1, 1.375, 1.75],
      ),
      (AdjustTool.shadows, (v) => v.shadows, [0.45, 0.725, 1, 1.275, 1.55]),
      (AdjustTool.vignette, (v) => v.vignette, [0, 0, 0, 0.5, 1]),
      (AdjustTool.grain, (v) => v.grain, [0, 0, 0, 0.02, 0.04]),
    ];

    for (final (tool, read, expected) in table) {
      test(tool.name, () {
        for (final (index, value) in const [
          -1.0,
          -0.5,
          0.0,
          0.5,
          1.0,
        ].indexed) {
          expect(
            read(ToneValues.of(_tool(tool, value))),
            closeTo(expected[index], 1e-9),
            reason: '$value',
          );
        }
      });
    }

    test('a tint: its channels, and twice its intensity', () {
      final values = ToneValues.of(
        _tint(AdjustTintRange.shadows, 0xFF336699, 0.5),
      );

      expect(values.highlightsTint, ToneTint.none);
      final ToneTint(:red, :green, :blue, :amount) = values.shadowsTint;
      expect(
        [red, green, blue, amount],
        [
          for (final channel in [0.2, 0.4, 0.6, 1.0]) closeTo(channel, 1e-9),
        ],
      );
    });

    test('a value under the threshold is the default', () {
      expect(
        ToneValues.of(_tool(AdjustTool.exposure, 0.0049)),
        ToneValues.of(AdjustPart()),
      );
      expect(
        ToneValues.of(_tool(AdjustTool.exposure, 0.005)),
        isNot(ToneValues.of(AdjustPart())),
      );
    });

    test('in a row, as shaders take them', () {
      final part = AdjustPart(
        values: const {
          AdjustTool.shadows: 1,
          AdjustTool.highlights: -1,
          AdjustTool.contrast: 1,
          AdjustTool.fade: 0.25,
          AdjustTool.saturation: -1,
          AdjustTool.exposure: 0.5,
          AdjustTool.warmth: -0.5,
          AdjustTool.grain: 1,
          AdjustTool.vignette: 0.75,
        },
        tints: {
          AdjustTintRange.shadows: AdjustTint(
            const EditColor(0xFFFF0000),
            intensity: 0.5,
          ),
          AdjustTintRange.highlights: AdjustTint(
            const EditColor(0xFF0000FF),
            intensity: 1,
          ),
        },
      );

      expect(ToneValues.of(part).toFloats(), [
        for (final value in [
          1.55, 0.25, 1.3, 0.25, 0.0, // the first five tools
          1.0, 0.0, 0.0, 1.0, // the shadows' tint
          0.0, 0.0, 1.0, 2.0, // the highlights' tint
          0.5, -0.5, 0.04, 0.75, // the last four
        ])
          closeTo(value, 1e-9),
      ]);
    });
  });

  group('the formula', () {
    // Worked out apart from this code: what the warm, the dark and the pale
    // colour become, of 255.
    final table = <(AdjustTool, Map<double, List<_Rgb>>)>[
      (
        AdjustTool.exposure,
        {
          1: [
            (243.93, 185.55, 107.67),
            (75.11, 107.67, 150.31),
            (253.6, 252.79, 250.61),
          ],
          -0.5: [
            (161.89, 87.07, 41.2),
            (27.03, 41.2, 63.41),
            (207.09, 199.53, 185.81),
          ],
        },
      ),
      (
        AdjustTool.contrast,
        {
          1: [
            (221.75, 117.75, 39.75),
            (13.75, 39.75, 78.75),
            (255, 255, 247.75),
          ],
          -0.5: [
            (189.12, 121.12, 70.12),
            (53.12, 70.12, 95.62),
            (218.88, 214.62, 206.12),
          ],
        },
      ),
      (
        AdjustTool.saturation,
        {
          0.5: [
            (235.35, 113.35, 21.85),
            (30.6, 61.1, 106.85),
            (237.45, 229.82, 214.57),
          ],
          -1: [
            (132.68, 132.68, 132.68),
            (57.91, 57.91, 57.91),
            (230.34, 230.34, 230.34),
          ],
        },
      ),
      (
        AdjustTool.warmth,
        {
          1: [
            (228.77, 134.74, 55.64),
            (58.83, 69.65, 87.15),
            (243.66, 234.44, 218.69),
          ],
          -0.5: [
            (194.44, 124.48, 75.99),
            (36.36, 62.93, 100.47),
            (233.33, 231.35, 224.82),
          ],
        },
      ),
      (
        AdjustTool.fade,
        {
          0.5: [
            (204.51, 128.32, 75.32),
            (60.37, 75.32, 100.63),
            (234.54, 230.5, 222.14),
          ],
          1: [
            (209.03, 136.64, 90.64),
            (80.73, 90.64, 111.26),
            (234.09, 231, 224.29),
          ],
        },
      ),
      (
        AdjustTool.highlights,
        {
          1: [
            (203.07, 127.53, 70.88),
            (40.1, 60.09, 90.08),
            (248.22, 246.53, 243.14),
          ],
          -0.5: [_warm, _dark, (224.58, 219.81, 210.25)],
        },
      ),
      (
        AdjustTool.shadows,
        {
          1: [_warm, (48.39, 72.59, 108.88), _pale],
          -0.5: [(189.3, 113.58, 56.79), (31.58, 47.37, 71.06), _pale],
        },
      ),
    ];

    for (final (tool, cases) in table) {
      for (final MapEntry(key: value, value: expected) in cases.entries) {
        test('${tool.name} at $value', () {
          final part = _tool(tool, value);
          _expect(_at(part, _warm), expected[0], 'warm');
          _expect(_at(part, _dark), expected[1], 'dark');
          _expect(_at(part, _pale), expected[2], 'pale');
        });
      }
    }

    test('vignette: from the corner to the middle', () {
      final half = _tool(AdjustTool.vignette, 0.5);
      final full = _tool(AdjustTool.vignette, 1);

      _expect(_at(half, _warm, u: 0, v: 0), (167.62, 82.42, 31.45), 'corner');
      _expect(_at(full, _warm, u: 0, v: 0), (100.5, 31.4, 6.48), 'corner');
      _expect(_at(half, _pale, u: 0.25), (234.35, 229.24, 219.02), 'aside');
      _expect(_at(full, _warm), _warm, 'middle');
    });

    test('tints: at half, and past it', () {
      for (final (range, color, intensity, expected) in [
        (AdjustTintRange.shadows, 0xFFFF4D4D, 0.5, (81.6, 69.7, 96.09)),
        (AdjustTintRange.shadows, 0xFFFF4D4D, 1.0, (123.19, 79.4, 102.18)),
        (AdjustTintRange.highlights, 0xFF2E8BC8, 0.5, (40.7, 60.27, 89.57)),
        (AdjustTintRange.highlights, 0xFF2E8BC8, 1.0, (41.4, 60.54, 89.14)),
      ]) {
        _expect(
          _at(_tint(range, color, intensity), _dark),
          expected,
          '${range.name} $intensity',
        );
      }
      _expect(
        _at(_tint(AdjustTintRange.highlights, 0xFF2E8BC8, 0.5), _pale),
        (192.17, 207.49, 210.48),
        'highlights, pale',
      );
    });

    test('all of them, in their order', () {
      final part = AdjustPart(
        values: const {
          AdjustTool.shadows: 0.4,
          AdjustTool.highlights: -0.3,
          AdjustTool.contrast: 0.2,
          AdjustTool.fade: 0.3,
          AdjustTool.saturation: 0.5,
          AdjustTool.exposure: 0.2,
          AdjustTool.warmth: -0.6,
          AdjustTool.vignette: 0.7,
        },
        tints: {
          AdjustTintRange.shadows: AdjustTint(
            const EditColor(0xFF0072BC),
            intensity: 0.25,
          ),
          AdjustTintRange.highlights: AdjustTint(
            const EditColor(0xFFF2E17C),
            intensity: 0.4,
          ),
        },
      );

      _expect(_at(part, _warm, u: 0.1, v: 0.8), (
        225.72,
        113.82,
        48.09,
      ), 'warm');
      _expect(_at(part, _dark, u: 0.1, v: 0.8), (24.02, 64.83, 119.6), 'dark');
      _expect(_at(part, _pale, u: 0.1, v: 0.8), (
        228.23,
        223.04,
        199.93,
      ), 'pale');
    });

    test('nothing set changes nothing; black and white stay numbers', () {
      for (final color in [_warm, _dark, _pale]) {
        _expect(_at(AdjustPart(), color), color, 'untouched');
      }
      for (final tool in AdjustTool.values) {
        for (final value in [-1.0, 1.0]) {
          for (final color in const [(0, 0, 0), (255, 255, 255)]) {
            final (r, g, b) = _at(_tool(tool, value), color, u: 0, v: 0);
            for (final channel in [r, g, b]) {
              expect(channel, inInclusiveRange(0, 255), reason: '$tool $value');
            }
          }
        }
      }
    });
  });

  group('grain', () {
    final reference = ToneReference(
      ToneValues.of(_tool(AdjustTool.grain, 1)),
      source: _source,
    );
    double strength(double level) {
      var sum = 0.0;
      const count = 100;
      for (var y = 0; y < count; y++) {
        for (var x = 0; x < count; x++) {
          final color = (r: level, g: level, b: level);
          final result = reference.colorAt(color, x / 997, y / 991);
          expect(result.r - result.g, closeTo(0, 1e-9), reason: 'no colour');
          sum += math.pow(result.r - level, 2);
        }
      }
      return math.sqrt(sum / (count * count));
    }

    test('a cell is 2.3 pixels of the original, at 2560 at most', () {
      final small = ToneValues.grainCells(const MediaDimensions(1150, 230));
      expect([small.x, small.y], [closeTo(500, 1e-9), closeTo(100, 1e-9)]);

      final large = ToneValues.grainCells(const MediaDimensions(5120, 2560));
      expect(
        [large.x * 2.3, large.y * 2.3],
        [closeTo(2560, 1e-6), closeTo(1280, 1e-6)],
      );
    });

    test('strong in the middle, weaker in the light, none in white', () {
      expect(strength(0.4), greaterThan(0.015));
      expect(strength(0.85), lessThan(strength(0.4) * 0.6));
      expect(strength(1), 0);
    });
  });

  test('a whole picture: alpha stays, clear stays clear', () {
    final image = PixelImage(
      size: const MediaDimensions(3, 1),
      rgba: Uint8List.fromList([
        ...[200, 120, 60, 255],
        // The same colour at a fifth.
        ...[40, 24, 12, 51],
        ...[0, 0, 0, 0],
      ]),
    );

    final result = ToneReference(
      ToneValues.of(_tool(AdjustTool.exposure, 1)),
      source: _source,
    ).apply(image);

    expect(result.rgba, [
      ...[244, 186, 108, 255],
      ...[49, 37, 22, 51],
      ...[0, 0, 0, 0],
    ]);
  });
}
