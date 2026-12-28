import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

import 'recipe_fixture.dart';

void main() {
  final all = RecipeFixture.full().adjust!;

  test('none leaves nothing of a part', () {
    expect(AdjustSupport.none.of(all).isIdentity, isTrue);
  });

  test('perPixel leaves out what needs the neighbours or is for stills', () {
    final drawn = AdjustSupport.perPixel.of(all);

    expect(drawn.values.keys, [
      AdjustTool.exposure,
      AdjustTool.contrast,
      AdjustTool.saturation,
      AdjustTool.warmth,
      AdjustTool.fade,
      AdjustTool.highlights,
      AdjustTool.shadows,
      AdjustTool.vignette,
    ]);
    expect(drawn.valueOf(AdjustTool.contrast), 0.07);
    expect(drawn.tints, all.tints);
    expect(drawn.curves, all.curves);
    expect(drawn.blur, isNull);
  });

  test('a part it draws whole comes back equal', () {
    final support = AdjustSupport(
      tools: AdjustTool.values.toSet(),
      tints: true,
      curves: true,
      blur: true,
    );
    expect(support.of(all), all);
  });

  test('compares by value', () {
    expect(
      const AdjustSupport(tools: {AdjustTool.fade, AdjustTool.contrast}),
      const AdjustSupport(tools: {AdjustTool.contrast, AdjustTool.fade}),
    );
    expect(AdjustSupport.perPixel, isNot(AdjustSupport.none));
  });
}
