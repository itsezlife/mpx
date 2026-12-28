import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'geometry_cases.dart';
import 'render_fixtures.dart';

void main() {
  Future<EditPreview> load({EditRecipe? recipe, int maxSide = 80}) async {
    final image = RenderFixtures.quarters();
    addTearDown(image.dispose);
    final preview = await EditPreview.load(
      EditSource.image(image),
      maxSide: maxSide,
      recipe: recipe,
    );
    addTearDown(preview.dispose);
    return preview;
  }

  group('the preview is the still, pixel for pixel', () {
    for (final entry in geometryCases) {
      test(entry.name, () async {
        final recipe = RenderFixtures.recipe(geometry: entry.geometry);
        final preview = await load(recipe: recipe);

        expect(
          (await RenderFixtures.shown(preview)).rgba,
          (await RenderFixtures.still(recipe)).rgba,
        );
      });
    }

    test('cut to a shape', () async {
      const clip = OutputClip.roundedRect(1 / 8);
      final preview = await load();

      expect(
        (await RenderFixtures.shown(preview, clip: clip)).rgba,
        (await RenderFixtures.still(
          preview.recipe,
          output: const OutputSpec(
            format: StillFormat.png,
            alpha: true,
            clip: clip,
          ),
        )).rgba,
      );
    });
  });

  test('without a recipe it starts from the source as it is', () async {
    final preview = await load();

    expect(preview.sourceSize, RenderFixtures.size);
    expect(
      preview.recipe,
      EditRecipe(source: const RecipeSource(RenderFixtures.size)),
    );
    expect(preview.isSettled, isTrue);
    expect(preview.failure, isNull);
  });

  test(
    'every change is shown at once; an equal recipe changes nothing',
    () async {
      final preview = await load();
      var notified = 0;
      preview.addListener(() => notified++);

      for (final entry in geometryCases.skip(1)) {
        preview.recipe = RenderFixtures.recipe(geometry: entry.geometry);
        expect((await RenderFixtures.shown(preview)).quarters, entry.quarters);
      }
      expect(notified, geometryCases.length - 1);

      preview.recipe = RenderFixtures.recipe(
        geometry: geometryCases.last.geometry,
      );
      expect(notified, geometryCases.length - 1);
    },
  );

  test('the whole picture is there before the crop', () async {
    final preview = await load(
      recipe: RenderFixtures.recipe(
        geometry: GeometryPart(
          center: SourcePoint(60, 30),
          size: SourceSize(40, 60),
          quarterTurns: 1,
        ),
      ),
    );

    final whole = RenderFixtures.draw(RenderFixtures.size, preview.paintSource);
    addTearDown(whole.dispose);

    expect((await PixelImage.read(whole)).quarters, 'RG/BY');
  });

  test(
    'it is reduced to the place it is shown in, in source space still',
    () async {
      final png = RenderFixtures.quarters();
      addTearDown(png.dispose);
      final bytes = await png.toByteData(format: ui.ImageByteFormat.png);

      final preview = await EditPreview.load(
        EditSource.bytes(bytes!.buffer.asUint8List()),
        maxSide: 20,
      );
      addTearDown(preview.dispose);

      expect(preview.sourceSize, RenderFixtures.size);
      expect((await RenderFixtures.shown(preview)).quarters, 'RG/BY');
    },
  );

  test('a source that is no picture fails to load', () async {
    await expectLater(
      EditPreview.load(
        const EditSource.file('/nowhere/at/all.jpg'),
        maxSide: 100,
      ),
      throwsA(isA<EditRenderFailed>()),
    );
  });
}
