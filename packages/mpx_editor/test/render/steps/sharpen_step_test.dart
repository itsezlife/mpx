import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

import '../../golden_baseline.dart';
import '../render_fixtures.dart';
import 'pass_references.dart';

AdjustPart _sharpen(double value) =>
    AdjustPart(values: {AdjustTool.sharpen: value});

PixelImage _reference(PixelImage image, double strength) =>
    PassReferences.map(image, (x, y, at) {
      final sides = [at(x - 1, y), at(x + 1, y), at(x, y - 1), at(x, y + 1)];
      final center = at(x, y);
      return [
        for (var channel = 0; channel < 3; channel++)
          center[channel] * (1 + 4 * strength) -
              sides.fold<double>(0, (sum, side) => sum + side[channel]) *
                  strength,
      ];
    });

void main() {
  useGoldenBaselines('test/render/steps/sharpen_step_test.dart');

  for (final (value, strength) in const [(0.5, 0.41), (1.0, 0.71)]) {
    test('at $value: each pixel moves away from its neighbours', () async {
      final untouched = await PassFixtures.still(null);
      final sharpened = await PassFixtures.still(_sharpen(value));

      final difference = PixelDifference(
        sharpened,
        _reference(untouched, strength),
      );
      expect(difference.most, lessThanOrEqualTo(1), reason: '$difference');
      expect(
        PixelDifference(sharpened, untouched).mean,
        greaterThan(1),
        reason: 'it does something',
      );
    });

    test('golden at $value', () async {
      await RenderGoldens.expectMatch(
        await PassFixtures.still(_sharpen(value)),
        'sharpen_${(value * 100).round()}',
      );
    });
  }

  test('a flat picture stays, also where it ends', () async {
    final pixels = await RenderFixtures.still(
      RenderFixtures.recipe(adjust: _sharpen(1)),
    );

    expect(pixels.quarters, 'RG/BY');
    expect(pixels.corners, 'RG/BY');
  });

  test('a reduced preview shows the reduced still', () async {
    final untouched = await PassFixtures.preview(null, scale: 4);
    final preview = await PassFixtures.preview(_sharpen(1), scale: 4);
    // The whole picture, sharpened at its own size and reduced by the draw.
    final whole = await PassFixtures.preview(
      _sharpen(1),
      scale: 4,
      maxSide: 640,
    );

    final shown = await PassFixtures.shownAt(preview, 160);
    final reduced = await PassFixtures.shownAt(whole, 160);
    final plain = await PassFixtures.shownAt(untouched, 160);

    final apart = PixelDifference(shown, reduced).mean;
    final effect = PixelDifference(reduced, plain).mean;
    expect(apart, lessThan(1), reason: 'effect $effect');
    // A kernel of the preview's own pixels at full strength is far off.
    final wrong = PixelDifference(_reference(plain, 0.71), reduced).mean;
    expect(wrong, greaterThan(apart * 3));
  });

  test('its slider makes no image', () async {
    final preview = await PassFixtures.preview(_sharpen(0.1));
    PassFixtures.imagesOfAFrame(preview);

    preview.recipe = PassFixtures.recipe(_sharpen(0.8));

    expect(preview.isSettled, isTrue);
    expect(PassFixtures.imagesOfAFrame(preview), 0);
  });
}
