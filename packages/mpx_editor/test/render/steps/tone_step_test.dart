import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../../golden_baseline.dart';
import '../render_fixtures.dart';
import 'pass_references.dart';

/// Colours of every kind in patches of four pixels, so that a tool meets
/// dark, light, grey and saturated ones all over the picture.
const _chart = MediaDimensions(96, 72);

const _all = {
  AdjustTool.shadows: 0.4,
  AdjustTool.highlights: -0.3,
  AdjustTool.contrast: 0.2,
  AdjustTool.fade: 0.3,
  AdjustTool.saturation: 0.5,
  AdjustTool.exposure: 0.2,
  AdjustTool.warmth: -0.6,
  AdjustTool.grain: 0.8,
  AdjustTool.vignette: 0.7,
};

AdjustPart _tint(AdjustTintRange range, int color, double intensity) =>
    AdjustPart(
      tints: {range: AdjustTint(EditColor(color), intensity: intensity)},
    );

final _curves = {
  'curves_all': ToneCurves(all: ToneCurve(const [0, 0.25, 0.7, 0.75, 1])),
  'curves_channels': ToneCurves(
    red: ToneCurve(const [0.2, 0.25, 0.5, 0.75, 1]),
    green: ToneCurve(const [0, 0.25, 0.3, 0.75, 1]),
    blue: ToneCurve(const [0, 0.25, 0.5, 0.75, 0.6]),
  ),
};

/// Every tool of the pass at two values.
final Map<String, AdjustPart> _cases = {
  for (final (tool, values) in const [
    (AdjustTool.exposure, [-0.5, 1.0]),
    (AdjustTool.contrast, [-1.0, 0.5]),
    (AdjustTool.saturation, [-1.0, 0.5]),
    (AdjustTool.warmth, [-0.5, 1.0]),
    (AdjustTool.fade, [0.5, 1.0]),
    (AdjustTool.highlights, [-1.0, 1.0]),
    (AdjustTool.shadows, [-1.0, 1.0]),
    (AdjustTool.vignette, [0.5, 1.0]),
    (AdjustTool.grain, [0.5, 1.0]),
  ])
    for (final value in values)
      '${tool.name}_${(value * 100).round()}': AdjustPart(
        values: {tool: value},
      ),
  for (final intensity in [0.5, 1.0]) ...{
    'tint_shadows_${(intensity * 100).round()}': _tint(
      AdjustTintRange.shadows,
      0xFFFF4D4D,
      intensity,
    ),
    'tint_highlights_${(intensity * 100).round()}': _tint(
      AdjustTintRange.highlights,
      0xFF2E8BC8,
      intensity,
    ),
  },
  for (final MapEntry(key: name, value: curves) in _curves.entries)
    name: AdjustPart(curves: curves),
};

void _paintChart(ui.Canvas canvas) {
  var index = 0;
  for (var y = 0; y < _chart.height; y += 4) {
    for (var x = 0; x < _chart.width; x += 4) {
      // Steps with no common measure walk through the whole cube.
      canvas.drawRect(
        ui.Rect.fromLTWH(x.toDouble(), y.toDouble(), 4, 4),
        ui.Paint()
          ..isAntiAlias = false
          ..color = ui.Color.fromARGB(
            255,
            index * 73 % 256,
            index * 151 % 256,
            index * 199 % 256,
          ),
      );
      index++;
    }
  }
}

EditRecipe _recipe(AdjustPart? adjust) =>
    EditRecipe(source: const RecipeSource(_chart), adjust: adjust);

Future<PixelImage> _still(
  AdjustPart? adjust, {
  void Function(ui.Canvas canvas) paint = _paintChart,
  OutputSpec output = const OutputSpec(),
}) async {
  final image = RenderFixtures.draw(_chart, paint);
  try {
    final still = await EditRender.still(
      source: EditSource.image(image),
      recipe: _recipe(adjust),
      output: output,
      encoder: FakePixelEncoder(),
    );
    return FakePixelEncoder.decode(still.bytes!);
  } finally {
    image.dispose();
  }
}

/// The largest and the mean difference of two pictures, of 255.
({int most, double mean}) _difference(PixelImage a, PixelImage b) {
  expect(a.size, b.size);
  var (most, sum) = (0, 0);
  for (var index = 0; index < a.rgba.length; index++) {
    final difference = (a.rgba[index] - b.rgba[index]).abs();
    if (difference > most) most = difference;
    sum += difference;
  }
  return (most: most, mean: sum / a.rgba.length);
}

void main() {
  useGoldenBaselines('test/render/steps/tone_step_test.dart');

  Future<EditPreview> load({EditRecipe? recipe, int maxSide = 96}) async {
    final image = RenderFixtures.draw(_chart, _paintChart);
    addTearDown(image.dispose);
    final preview = await EditPreview.load(
      EditSource.image(image),
      maxSide: maxSide,
      recipe: recipe,
    );
    addTearDown(preview.dispose);
    return preview;
  }

  Future<void> settle(EditPreview preview) async {
    while (!preview.isSettled) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  group('the shader is the reference', () {
    final parts = {
      ..._cases,
      'all': AdjustPart(
        values: _all,
        curves: _curves['curves_channels']!,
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
      ),
    };

    for (final MapEntry(key: name, value: part) in parts.entries) {
      test(name, () async {
        final expected = ToneReference(
          ToneValues.of(part),
          source: _chart,
          curves: part.curves,
        ).apply(await _still(null));
        final actual = await _still(part);

        final difference = _difference(actual, expected);
        expect(difference.most, lessThanOrEqualTo(1), reason: '$difference');
        expect(
          _difference(actual, await _still(null)).mean,
          greaterThan(0.4),
          reason: 'it does something',
        );
      });
    }

    test('under a clear picture nothing is coloured', () async {
      void half(ui.Canvas canvas) => canvas.drawRect(
        const ui.Rect.fromLTWH(0, 0, 48, 72),
        ui.Paint()..color = const ui.Color(0x80FF8040),
      );
      const output = OutputSpec(format: StillFormat.png, alpha: true);
      final part = AdjustPart(values: _all);
      final untouched = await _still(null, paint: half, output: output);

      final actual = await _still(part, paint: half, output: output);

      expect(actual.at(20, 20)[3], 128);
      expect(actual.at(70, 20), [0, 0, 0, 0]);
      final expected = ToneReference(
        ToneValues.of(part),
        source: _chart,
      ).apply(untouched);
      expect(_difference(actual, expected).most, lessThanOrEqualTo(1));
    });
  });

  group('goldens', () {
    for (final MapEntry(key: name, value: part) in _cases.entries) {
      test(name, () async {
        await RenderGoldens.expectMatch(await _still(part), 'tone_$name');
      });
    }
  });

  group('while a slider moves', () {
    test('every value is drawn at once, the last one too', () async {
      final preview = await load(
        recipe: _recipe(AdjustPart(values: const {AdjustTool.fade: 0.1})),
      );
      await settle(preview);

      for (var step = 1; step <= 20; step++) {
        final part = AdjustPart(values: {AdjustTool.exposure: step / 20});
        preview.recipe = _recipe(part);

        // Nothing is awaited: the value is in the very next frame.
        expect(preview.isSettled, isTrue);
        final shown = await RenderFixtures.shown(preview);
        expect(shown.rgba, (await _still(part)).rgba, reason: '$step');
      }
    });

    test('back at the default the picture is the source', () async {
      final preview = await load(
        recipe: _recipe(AdjustPart(values: const {AdjustTool.fade: 1})),
      );
      await settle(preview);

      preview.recipe = _recipe(null);

      expect(
        (await RenderFixtures.shown(preview)).rgba,
        (await _still(null)).rgba,
      );
    });

    test('in source space: a crop does not move the vignette', () async {
      final part = AdjustPart(values: const {AdjustTool.vignette: 1});
      final whole = await _still(part);
      final preview = await load(
        recipe: _recipe(part).withGeometry(
          GeometryPart(center: SourcePoint(24, 18), size: SourceSize(48, 36)),
        ),
      );
      await settle(preview);

      final corner = await RenderFixtures.shown(preview);

      for (final (x, y) in [(1, 1), (22, 14), (46, 34)]) {
        expect(corner.at(x, y), whole.at(x, y));
      }
    });
  });

  test('turned, cropped and at another scale, each pixel takes the colour of '
      'its place in the picture', () async {
    const color = (r: 0.8, g: 0.6, b: 0.4);
    final part = AdjustPart(
      values: const {AdjustTool.vignette: 1, AdjustTool.grain: 1},
    );
    final image = RenderFixtures.draw(
      _chart,
      (canvas) =>
          canvas.drawColor(const ui.Color(0xFFCC9966), ui.BlendMode.src),
    );
    addTearDown(image.dispose);
    final preview = await EditPreview.load(
      EditSource.image(image),
      maxSide: 96,
      recipe: _recipe(part).withGeometry(
        GeometryPart(
          center: SourcePoint(36, 32),
          size: SourceSize(40, 30),
          angle: EditAngle.degrees(10),
          quarterTurns: 1,
        ),
      ),
    );
    addTearDown(preview.dispose);
    await settle(preview);

    // Five pixels to one of the source: the grain stays the source's.
    const scale = 5.0;
    final frame = preview.frame;
    final drawn = RenderFixtures.draw(
      MediaDimensions(frame.size.width.round(), frame.size.height.round()),
      (canvas) => preview.paint(canvas, frame.size),
      scale: scale,
    );
    addTearDown(drawn.dispose);
    final shown = await PixelImage.read(drawn);

    final reference = ToneReference(ToneValues.of(part), source: _chart);
    for (var y = 3; y < shown.size.height - 3; y += 7) {
      for (var x = 3; x < shown.size.width - 3; x += 7) {
        final place = frame.toSource(
          ui.Offset((x + 0.5) / scale, (y + 0.5) / scale),
        );
        final expected = reference.colorAt(
          color,
          place.dx / _chart.width,
          place.dy / _chart.height,
        );
        expect(shown.at(x, y).take(3), [
          for (final channel in [expected.r, expected.g, expected.b])
            closeTo(channel * 255, 1.5),
        ], reason: 'at $x, $y');
      }
    }
  });

  test('a curve is drawn at once, and costs its table alone', () async {
    ToneCurves curves(double level) =>
        ToneCurves(all: ToneCurve.linear.withLevel(ToneLevel.midtones, level));
    final preview = await load(
      recipe: _recipe(AdjustPart(curves: curves(0.6))),
    );
    await settle(preview);
    PassFixtures.imagesOfAFrame(preview);

    for (var step = 0; step <= 10; step++) {
      if (step == 5) continue; // Linear: nothing to draw.
      final part = AdjustPart(curves: curves(step / 10));
      preview.recipe = _recipe(part);

      expect(preview.isSettled, isTrue);
      expect(PassFixtures.imagesOfAFrame(preview), 1);
      expect(PassFixtures.imagesOfAFrame(preview), 0);
      final shown = await RenderFixtures.shown(preview);
      expect(shown.rgba, (await _still(part)).rgba, reason: '$step');
    }
  });
}
