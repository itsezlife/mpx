import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../render/render_fixtures.dart';
import '../test_fonts.dart';
import 'session_driver.dart';

void main() {
  const host = EntityTypefaces({
    TypefaceKey('default'): EntityTypeface(families: ['Host']),
  });

  setUpAll(() => TestFonts.load('Host', ['Roboto-Medium']));

  // The preview and the result of a text, with the typefaces of [policy].
  Future<(PixelImage, PixelImage, EditRecipe)> texts(
    EntitiesPolicy? policy,
  ) async {
    final driver = await SessionDriver.open(entities: policy);
    driver.session.entities
      ..addText()
      ..editText('Wig')
      ..commitEdit();
    final shown = await driver.shown();
    final recipe = driver.recipe;
    final result = (await driver.finish())!;
    final file = driver.fakeFiles.files[result.stillFile]!;
    return (shown, FakePixelEncoder.decode(file), recipe);
  }

  test("the preview and the result have the typefaces of the entities' "
      'policy', () async {
    final (shown, still, recipe) = await texts(
      EntitiesPolicy.$Android.copyWith(typefaces: host),
    );
    final (otherShown, otherStill, _) = await texts(null);

    // The same recipe drawn with the host's typefaces, and with no session.
    final expected = await RenderFixtures.still(
      recipe,
      content: const RenderContent(typefaces: host),
    );
    expect(still.rgba, expected.rgba);
    expect(shown.rgba, isNot(otherShown.rgba));
    expect(still.rgba, isNot(otherStill.rgba));
  });
}
