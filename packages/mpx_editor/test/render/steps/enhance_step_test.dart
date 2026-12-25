import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

import '../../golden_baseline.dart';
import '../render_fixtures.dart';
import 'pass_references.dart';

AdjustPart _enhance(double value, [Map<AdjustTool, double> more = const {}]) =>
    AdjustPart(values: {AdjustTool.enhance: value, ...more});

void main() {
  useGoldenBaselines('test/render/steps/enhance_step_test.dart');

  for (final value in const [0.5, 1.0]) {
    test('at $value the shader is the reference', () async {
      final untouched = await PassFixtures.still(null);
      final enhanced = await PassFixtures.still(_enhance(value));

      final expected = EnhanceReference(
        EnhanceTable.of(untouched),
        value,
      ).apply(untouched);
      final difference = PixelDifference(enhanced, expected);
      expect(difference.most, lessThanOrEqualTo(2), reason: '$difference');
      expect(difference.mean, lessThan(0.3), reason: '$difference');
      expect(PixelDifference(enhanced, untouched).mean, greaterThan(2));
    });

    test('golden at $value', () async {
      await RenderGoldens.expectMatch(
        await PassFixtures.still(_enhance(value)),
        'enhance_${(value * 100).round()}',
      );
    });
  }

  test('a preview and a still of two sizes agree', () async {
    final preview = await PassFixtures.preview(_enhance(1), scale: 4);
    final whole = await PassFixtures.preview(
      _enhance(1),
      scale: 4,
      maxSide: 640,
    );

    final difference = PixelDifference(
      await PassFixtures.shownAt(preview, 160),
      await PassFixtures.shownAt(whole, 160),
    );
    expect(difference.mean, lessThan(1.5), reason: '$difference');
  });

  test('its slider and those after it learn nothing again', () async {
    final preview = await PassFixtures.preview(_enhance(0.1));
    PassFixtures.imagesOfAFrame(preview);

    for (var step = 2; step <= 10; step++) {
      preview.recipe = PassFixtures.recipe(_enhance(step / 10));
      expect(preview.isSettled, isTrue, reason: 'nothing is read back');
      expect(PassFixtures.imagesOfAFrame(preview), 0);
    }

    preview.recipe = PassFixtures.recipe(
      _enhance(1, const {AdjustTool.exposure: 0.1}),
    );
    await PassFixtures.settle(preview);
    PassFixtures.imagesOfAFrame(preview);
    for (var step = 2; step <= 10; step++) {
      preview.recipe = PassFixtures.recipe(
        _enhance(1, {AdjustTool.exposure: step / 10}),
      );
      expect(preview.isSettled, isTrue);
      expect(PassFixtures.imagesOfAFrame(preview), 0);
    }
  });

  test('off and on again it is there at once', () async {
    final preview = await PassFixtures.preview(_enhance(1));
    final before = await PassFixtures.shownAt(preview, 160);
    preview.recipe = PassFixtures.recipe(null);

    preview.recipe = PassFixtures.recipe(_enhance(1));

    expect(preview.isSettled, isTrue);
    expect((await PassFixtures.shownAt(preview, 160)).rgba, before.rgba);
  });

  test('it learns from the picture the skin tool leaves', () async {
    final preview = await PassFixtures.preview(
      _enhance(1, const {AdjustTool.skin: 0.2}),
    );

    // A burst: the last value is learned from, whichever were left out.
    late AdjustPart last;
    for (var step = 3; step <= 10; step++) {
      last = _enhance(1, {AdjustTool.skin: step / 10});
      preview.recipe = PassFixtures.recipe(last);
    }
    await PassFixtures.settle(preview);

    expect(
      (await PassFixtures.shownAt(preview, 160)).rgba,
      (await PassFixtures.still(last)).rgba,
    );
  });
}
