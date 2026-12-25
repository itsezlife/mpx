import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

const _warm = (200, 120, 60);
const _dark = (40, 60, 90);
const _pale = (235, 230, 220);

List<double> _at(ToneCurves curves, (int, int, int) color) {
  final (r, g, b) = color;
  final result = ToneReference(
    ToneValues.of(AdjustPart()),
    source: const MediaDimensions(100, 100),
    curves: curves,
  ).colorAt((r: r / 255, g: g / 255, b: b / 255), 0.5, 0.5);
  return [result.r * 255, result.g * 255, result.b * 255];
}

void main() {
  group('the table', () {
    test('goes through the levels, smoothly between them', () {
      final table = ToneCurveTable.of(
        ToneCurves(all: ToneCurve(const [0, 0.25, 0.7, 0.75, 1])),
      );

      // Worked out apart from this code.
      for (final (value, output) in const [
        (0.0, 0.0),
        (0.1, 0.0724),
        (0.25, 0.25),
        (0.4, 0.5392),
        (0.5, 0.7),
        (0.6, 0.7392),
        (0.9, 0.9084),
        (1.0, 1.0),
      ]) {
        expect(
          table.valueOf(CurveChannel.all, value),
          closeTo(output, 0.003),
          reason: '$value',
        );
      }
    });

    test('is 256 by 2, opaque: the channels above, all of them below', () {
      final table = ToneCurveTable.of(
        ToneCurves(
          all: ToneCurve(const [0.1, 0.25, 0.5, 0.75, 1]),
          red: ToneCurve(const [0.2, 0.25, 0.5, 0.75, 1]),
          green: ToneCurve(const [0.4, 0.4, 0.5, 0.75, 1]),
          blue: ToneCurve(const [0.6, 0.6, 0.6, 0.75, 1]),
        ),
      );

      final PixelImage(:size, :rgba) = table.pixels;
      expect(size, const MediaDimensions(256, 2));
      expect(rgba.sublist(0, 4), [51, 102, 153, 255]);
      expect(rgba.sublist(255 * 4, 256 * 4), [255, 255, 255, 255]);
      expect(rgba.sublist(256 * 4, 257 * 4), [26, 26, 26, 255]);
    });

    test('never leaves 0 to 1, however steep the levels', () {
      final table = ToneCurveTable.of(
        ToneCurves(all: ToneCurve(const [0, 1, 0, 1, 0])),
      );

      for (var value = 0.0; value <= 1; value += 0.01) {
        expect(table.valueOf(CurveChannel.all, value), inInclusiveRange(0, 1));
      }
    });
  });

  group('the formula', () {
    ToneCurve curve(List<double> levels) => ToneCurve(levels);
    // Worked out apart from this code, of 255.
    final cases = <(String, ToneCurves, List<List<double>>)>[
      (
        'all, the middle up',
        ToneCurves(all: curve([0, 0.25, 0.7, 0.75, 1])),
        [
          [226.24, 174.87, 139.26],
          [37.61, 60.42, 90.75],
          [237.89, 235.2, 229.56],
        ],
      ),
      (
        'red alone',
        ToneCurves(red: curve([0, 0.5, 0.5, 0.75, 1])),
        [
          [200.52, 120.0, 59.9],
          [83.8, 59.9, 90.0],
          [240.16, 237.84, 232.95],
        ],
      ),
      (
        'each channel its own',
        ToneCurves(
          red: curve([0.2, 0.25, 0.5, 0.75, 1]),
          green: curve([0, 0.25, 0.3, 0.75, 1]),
          blue: curve([0, 0.25, 0.5, 0.75, 0.6]),
        ),
        [
          [200.52, 70.64, 59.9],
          [54.7, 61.22, 90.0],
          [240.16, 239.81, 171.39],
        ],
      ),
      (
        'all, then the channels',
        ToneCurves(
          all: curve([0.1, 0.3, 0.6, 0.8, 0.9]),
          red: curve([0, 0.2, 0.5, 0.75, 1]),
          blue: curve([0.1, 0.4, 0.5, 0.75, 1]),
        ),
        [
          [213.36, 147.52, 116.47],
          [35.3, 71.78, 118.45],
          [231.09, 227.33, 219.57],
        ],
      ),
    ];

    for (final (name, curves, expected) in cases) {
      test(name, () {
        for (final (index, color) in [_warm, _dark, _pale].indexed) {
          expect(_at(curves, color), [
            // The table's own steps are up to half a level each.
            for (final channel in expected[index]) closeTo(channel, 1.1),
          ], reason: '$color');
        }
      });
    }

    test('linear curves change nothing', () {
      expect(_at(ToneCurves.linear, _dark), [
        for (final channel in [40, 60, 90]) closeTo(channel, 1e-9),
      ]);
    });

    test('black, white and greys stay without colour', () {
      final curves = ToneCurves(all: curve([0.2, 0.3, 0.4, 0.8, 0.9]));
      for (final level in [0, 1, 128, 254, 255]) {
        final [r, g, b] = _at(curves, (level, level, level));
        expect([g, b], [r, r]);
        expect(r, inInclusiveRange(0, 255));
      }
    });

    test('they come before the other tools', () {
      final exposed = ToneValues.of(
        AdjustPart(values: const {AdjustTool.exposure: 0.5}),
      );
      final curves = ToneCurves(all: curve([0, 0.25, 0.7, 0.75, 1]));
      const source = MediaDimensions(10, 10);
      const color = (r: 0.6, g: 0.4, b: 0.3);

      final both = ToneReference(exposed, source: source, curves: curves);
      final apart = ToneReference(exposed, source: source).colorAt(
        ToneReference(
          ToneValues.of(AdjustPart()),
          source: source,
          curves: curves,
        ).colorAt(color, 0.5, 0.5),
        0.5,
        0.5,
      );

      expect(both.colorAt(color, 0.5, 0.5).r, closeTo(apart.r, 1e-9));
      expect(both.colorAt(color, 0.5, 0.5).b, closeTo(apart.b, 1e-9));
    });
  });
}
