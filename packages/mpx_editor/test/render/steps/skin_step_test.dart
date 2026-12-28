import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

import '../../golden_baseline.dart';
import '../render_fixtures.dart';
import 'pass_references.dart';

AdjustPart _skin(double value, [Map<AdjustTool, double> more = const {}]) =>
    AdjustPart(values: {AdjustTool.skin: value, ...more});

// The natural spline through (0, 0), (0.47, 0.57) and (1, 1).
double _raised(double x) {
  final (h, k, bend) = (0.47, 0.53, -1.204335);
  if (x < h) {
    final t = x / h;
    return t * 0.57 + h * h / 6 * bend * (t * t * t - t);
  }
  final a = (1 - x) / k;
  return a * 0.57 + 1 - a + k * k / 6 * bend * (a * a * a - a);
}

double _kept(double detail) {
  var hard = detail.clamp(0.0, 1.0);
  for (var pass = 0; pass < 3; pass++) {
    hard = hard < 0.5 ? 2 * hard * hard : 1 - 2 * (1 - hard) * (1 - hard);
  }
  return ((hard * 255 - 75) / 89).clamp(0.0, 1.0);
}

PixelImage _reference(PixelImage image, double strength) {
  final detail = PassReferences.map(image, (x, y, at) {
    final [_, g, b] = at(x, y);
    return [g * b, g * b, g * b];
  });
  final around = PassReferences.blur(detail, image.size.width * 0.006);
  return PassReferences.map(image, (x, y, at) {
    final color = at(x, y);
    final near = around.rgba[(y * image.size.width + x) * 4] / 255;
    final kept = _kept((color[1] * color[2] - near) / 2 + 0.5);
    return [
      for (final c in color) c + (_raised(c) - c) * strength * (1 - kept),
    ];
  });
}

void main() {
  useGoldenBaselines('test/render/steps/skin_step_test.dart');

  test('the curves of the reference, worked out apart', () {
    for (final (from, to) in const [
      (0.0, 0.0),
      (0.2, 0.258),
      (0.47, 0.57),
      (0.6, 0.69379),
      (0.8, 0.85598),
      (1.0, 1.0),
    ]) {
      expect(_raised(from), closeTo(to, 1e-5));
    }
    for (final (from, to) in const [(0.4, 0.0), (0.5, 0.58989), (0.6, 1.0)]) {
      expect(_kept(from), closeTo(to, 1e-5));
    }
  });

  for (final value in const [0.5, 1.0]) {
    test('at $value the shader is the reference', () async {
      // Twice as large: the kernel is then two pixels wide.
      final untouched = await PassFixtures.still(null, scale: 2);
      final softened = await PassFixtures.still(_skin(value), scale: 2);

      final difference = PixelDifference(
        softened,
        _reference(untouched, value),
      );
      expect(difference.mean, lessThan(0.25), reason: '$difference');
      expect(difference.most, lessThanOrEqualTo(3), reason: '$difference');
      expect(PixelDifference(softened, untouched).mean, greaterThan(2));
    });

    test('golden at $value', () async {
      await RenderGoldens.expectMatch(
        await PassFixtures.still(_skin(value), scale: 2),
        'skin_${(value * 100).round()}',
      );
    });
  }

  test('a preview and a still of two sizes agree', () async {
    final preview = await PassFixtures.preview(
      _skin(1),
      scale: 4,
      maxSide: 320,
    );
    final whole = await PassFixtures.preview(_skin(1), scale: 4, maxSide: 640);

    final difference = PixelDifference(
      await PassFixtures.shownAt(preview, 320),
      await PassFixtures.shownAt(whole, 320),
    );
    expect(difference.mean, lessThan(1), reason: '$difference');
  });

  test('its slider and those after it blur nothing again', () async {
    final preview = await PassFixtures.preview(_skin(0.1));
    PassFixtures.imagesOfAFrame(preview);
    for (var step = 2; step <= 10; step++) {
      preview.recipe = PassFixtures.recipe(_skin(step / 10));
      expect(PassFixtures.imagesOfAFrame(preview), 0);
    }

    preview.recipe = PassFixtures.recipe(
      _skin(1, const {AdjustTool.fade: 0.1}),
    );
    await PassFixtures.settle(preview);
    PassFixtures.imagesOfAFrame(preview);
    preview.recipe = PassFixtures.recipe(
      _skin(1, const {AdjustTool.fade: 0.7}),
    );
    expect(PassFixtures.imagesOfAFrame(preview), 0);
  });
}
