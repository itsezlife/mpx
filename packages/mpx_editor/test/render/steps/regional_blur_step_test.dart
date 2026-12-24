import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

import '../../golden_baseline.dart';
import '../render_fixtures.dart';
import 'pass_references.dart';

final _radial = RegionalBlur(
  shape: RegionalBlurShape.radial,
  centerX: 0.4,
  centerY: 0.6,
  size: 0.45,
  falloff: 0.2,
  angle: EditAngle.zero,
  intensity: 0.5,
);
final _linear = _radial.copyWith(
  shape: RegionalBlurShape.linear,
  angle: EditAngle.degrees(30),
);

AdjustPart _part(
  RegionalBlur blur, [
  Map<AdjustTool, double> values = const {},
]) => AdjustPart(blur: blur, values: values);

PixelImage _reference(PixelImage image, RegionalBlur blur) {
  final blurred = PassReferences.blur(image, blur.intensity * 6);
  return PassReferences.map(image, (x, y, at) {
    final mask = PassReferences.maskOf(blur, image.size, x + 0.5, y + 0.5);
    final index = (y * image.size.width + x) * 4;
    return [
      for (final (channel, c) in at(x, y).indexed)
        c + (blurred.rgba[index + channel] / 255 - c) * mask,
    ];
  });
}

void main() {
  useGoldenBaselines('test/render/steps/regional_blur_step_test.dart');

  for (final (name, blur) in [
    ('radial', _radial),
    ('linear', _linear),
    ('radial_weak', _radial.copyWith(intensity: 0.2)),
  ]) {
    test('$name: the shaders are the reference', () async {
      final untouched = await PassFixtures.still(null);
      final blurred = await PassFixtures.still(_part(blur));

      final difference = PixelDifference(blurred, _reference(untouched, blur));
      expect(difference.most, lessThanOrEqualTo(2), reason: '$difference');
      expect(PixelDifference(blurred, untouched).mean, greaterThan(0.5));
    });

    test('golden $name', () async {
      await RenderGoldens.expectMatch(
        await PassFixtures.still(_part(blur)),
        'regional_blur_$name',
      );
    });
  }

  test('sharp within the falloff, whole past the size', () async {
    final untouched = await PassFixtures.still(null);
    final blurred = await PassFixtures.still(_part(_radial));

    // The centre is at 64, 72; the shorter side is 120.
    expect(blurred.at(64, 72), untouched.at(64, 72));
    expect(blurred.at(64 + 23, 72), untouched.at(64 + 23, 72));
    final whole = PassReferences.blur(untouched, 3);
    for (final (channel, value) in blurred.at(150, 20).indexed) {
      expect(value, closeTo(whole.at(150, 20)[channel], 2));
    }
  });

  test('a strong blur runs reduced and looks the same', () async {
    final strong = _radial.copyWith(intensity: 1);
    final untouched = await PassFixtures.still(null);

    final blurred = await PassFixtures.still(_part(strong));
    final expected = _reference(untouched, strong);
    final difference = PixelDifference(blurred, expected);
    expect(difference.mean, lessThan(0.5), reason: '$difference');
    // Not where the kernel reaches past an edge: what goes on out there is the
    // reduced copy's edge, the mean of two pixels and not the last one.
    for (var y = 18; y < 102; y += 3) {
      for (var x = 18; x < 142; x += 3) {
        for (final (channel, value) in blurred.at(x, y).indexed) {
          expect(value, closeTo(expected.at(x, y)[channel], 2));
        }
      }
    }
  });

  test('a preview and a still of two sizes agree', () async {
    for (final blur in [_radial, _linear.copyWith(intensity: 1)]) {
      final preview = await PassFixtures.preview(_part(blur), scale: 4);
      final whole = await PassFixtures.preview(
        _part(blur),
        scale: 4,
        maxSide: 640,
      );
      final plain = await PassFixtures.preview(null, scale: 4);

      final shown = await PassFixtures.shownAt(preview, 160);
      final reduced = await PassFixtures.shownAt(whole, 160);

      final apart = PixelDifference(shown, reduced).mean;
      expect(apart, lessThan(0.6));
      // The same kernel in the preview's own pixels is far off.
      final wrong = _reference(await PassFixtures.shownAt(plain, 160), blur);
      expect(PixelDifference(wrong, reduced).mean, greaterThan(apart * 3));
    }
  });

  group('what a frame makes', () {
    test('nothing, while the region moves', () async {
      final preview = await PassFixtures.preview(
        _part(_radial, const {AdjustTool.fade: 0.5}),
      );
      PassFixtures.imagesOfAFrame(preview);

      for (final blur in [
        _radial.copyWith(centerX: 0.2),
        _radial.copyWith(size: 0.7),
        _radial.copyWith(falloff: 0.3),
        _linear,
        _linear.copyWith(angle: EditAngle.degrees(80)),
      ]) {
        preview.recipe = PassFixtures.recipe(
          _part(blur, const {AdjustTool.fade: 0.5}),
        );
        expect(preview.isSettled, isTrue);
        expect(PassFixtures.imagesOfAFrame(preview), 0, reason: '$blur');
      }
    });

    test('two passes for another strength, no picture below', () async {
      final preview = await PassFixtures.preview(
        _part(_radial, const {AdjustTool.fade: 0.5}),
      );
      PassFixtures.imagesOfAFrame(preview);

      preview.recipe = PassFixtures.recipe(
        _part(_radial.copyWith(intensity: 0.3), const {AdjustTool.fade: 0.5}),
      );

      expect(PassFixtures.imagesOfAFrame(preview), 2);
    });

    test('the picture below and two passes, for another colour', () async {
      const slow = {
        AdjustTool.skin: 0.5,
        AdjustTool.enhance: 0.5,
        AdjustTool.sharpen: 0.5,
      };
      final preview = await PassFixtures.preview(
        _part(_radial, const {...slow, AdjustTool.fade: 0.1}),
      );
      PassFixtures.imagesOfAFrame(preview);

      for (var step = 2; step <= 10; step++) {
        preview.recipe = PassFixtures.recipe(
          _part(_radial, {...slow, AdjustTool.fade: step / 10}),
        );
        // The three slow tools below the colours are not run again.
        expect(preview.isSettled, isTrue);
        expect(PassFixtures.imagesOfAFrame(preview), 3);
      }
      expect(PassFixtures.imagesOfAFrame(preview), 0, reason: 'a still frame');
    });
  });
}
