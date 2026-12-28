import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

import 'recipe_fixture.dart';

void main() {
  const photo = RecipeSource(MediaDimensions(4000, 3000));
  const video = RecipeSource(
    MediaDimensions(1920, 1080),
    duration: Duration(seconds: 10),
  );
  const second = Duration(seconds: 1);

  test('identity parts are absent, so an untouched item is empty', () {
    final recipe = EditRecipe(
      source: video,
      geometry: GeometryPart.full(video.size),
      adjust: AdjustPart(),
      paint: PaintPart(const []),
      entities: EntitiesPart(const []),
      cutout: CutoutPart(),
      video: const VideoPart(),
    );
    expect(recipe, EditRecipe(source: video));
    expect(recipe.isEmpty, isTrue);
    expect(recipe.geometry, isNull);
    expect(recipe.video, isNull);
  });

  test('a change undone by hand leaves no change behind', () {
    final opened = RecipeFixture.full();
    final touched = opened.withAdjust(
      opened.adjust!.withValue(AdjustTool.exposure, -0.7),
    );
    expect(touched, isNot(opened));
    expect(touched.withAdjust(opened.adjust), opened);
    expect(touched.withAdjust(opened.adjust).hashCode, opened.hashCode);
  });

  test('each part is replaced or removed alone', () {
    final full = RecipeFixture.full();
    final empty = EditRecipe(source: full.source);
    for (final (without, only) in [
      (full.withGeometry(null), empty.withGeometry(full.geometry)),
      (full.withAdjust(null), empty.withAdjust(full.adjust)),
      (full.withPaint(null), empty.withPaint(full.paint)),
      (full.withEntities(null), empty.withEntities(full.entities)),
      (full.withCutout(null), empty.withCutout(full.cutout)),
      (full.withVideo(null), empty.withVideo(full.video)),
    ]) {
      expect(without, isNot(full));
      expect(without.isEmpty, isFalse);
      expect(only.isEmpty, isFalse);
      expect(only, isNot(without));
    }
  });

  test('a stored crop never shows past the picture', () {
    final recipe = EditRecipe(
      source: photo,
      geometry: GeometryPart(
        center: SourcePoint(0, 0),
        size: SourceSize(1000, 1000),
      ),
    );
    expect(recipe.geometry!.center, SourcePoint(500, 500));
  });

  group('video', () {
    EditRecipe trimmed(Duration start, Duration end) => EditRecipe(
      source: video,
      video: VideoPart(trim: VideoTrim(start, end)),
    );

    test('a trim of the whole video is absent', () {
      expect(trimmed(Duration.zero, second * 10).isEmpty, isTrue);
      expect(trimmed(Duration.zero, second * 60).isEmpty, isTrue);
      expect(trimmed(Duration.zero, second * 9).isEmpty, isFalse);
    });

    test('a trim ends with the video', () {
      expect(
        trimmed(second * 4, second * 60).video!.trim,
        VideoTrim(second * 4, second * 10),
      );
    });

    test('a trim has a length and a start', () {
      expect(() => VideoTrim(second, second), throwsArgumentError);
      expect(() => VideoTrim(-second, second), throwsArgumentError);
    });

    test('muted, a cover or a start frame alone is a change', () {
      for (final part in [
        const VideoPart(muted: true),
        const VideoPart(cover: VideoCover.frame(Duration.zero)),
        VideoPart(cover: VideoCover.image(RecipeAssetId('cover.jpg'))),
        const VideoPart(avatarStart: second),
      ]) {
        expect(part.isIdentity, isFalse);
        expect(EditRecipe(source: video, video: part).isEmpty, isFalse);
      }
    });

    test('a cover time past the end is the end', () {
      expect(
        EditRecipe(
          source: video,
          video: VideoPart(cover: VideoCover.frame(second * 99)),
        ).video!.cover,
        VideoCover.frame(second * 10),
      );
    });
  });

  group('cutout', () {
    final path = StrokePath([StrokePoint(1, 1)]);

    test('any of its three fields is a change, none is identity', () {
      expect(CutoutPart().isIdentity, isTrue);
      expect(CutoutPart(outline: 0).isIdentity, isTrue);
      expect(CutoutPart(outline: 0.3).isIdentity, isFalse);
      expect(
        CutoutPart(baseMask: RecipeAssetId('mask.png')).isIdentity,
        isFalse,
      );
      expect(
        CutoutPart(
          strokes: [MaskStroke(mode: MaskMode.erase, size: 20, path: path)],
        ).isIdentity,
        isFalse,
      );
    });

    test('the outline clamps; a stroke without points is nothing', () {
      expect(CutoutPart(outline: 4).outline, 1);
      expect(
        CutoutPart(
          strokes: [
            MaskStroke(
              mode: MaskMode.restore,
              size: 20,
              path: StrokePath(const []),
            ),
          ],
        ).isIdentity,
        isTrue,
      );
    });
  });

  test('it lists the host content and every file it names', () {
    final recipe = RecipeFixture.full();
    expect(recipe.hostContent, {
      const HostContentKey('emoji:1'),
      const HostContentKey('sticker:7'),
    });
    expect(recipe.assets, {
      RecipeAssetId('photo.jpg'),
      RecipeAssetId('mask.png'),
      RecipeAssetId('cover.jpg'),
    });
    expect(EditRecipe(source: photo).assets, isEmpty);
  });

  group('output spec', () {
    test('its defaults are the pipeline limits', () {
      const spec = OutputSpec();
      expect(spec.maxSide, 2560);
      expect(spec.format, StillFormat.jpeg);
      expect(spec.alpha, isFalse);
      expect(spec.clip, isNull);
    });

    test('a scenario is a const value', () {
      const sticker = OutputSpec(
        maxSide: 512,
        upscale: true,
        format: StillFormat.webp,
        quality: 100,
        alpha: true,
        clip: OutputClip.roundedRect(1 / 8),
      );
      expect(
        sticker,
        // Built at run time, to compare by value.
        // ignore: prefer_const_constructors
        OutputSpec(
          maxSide: 512,
          upscale: true,
          format: StillFormat.webp,
          quality: 100,
          alpha: true,
          // The same reason as above.
          // ignore: prefer_const_constructors
          clip: OutputClip.roundedRect(1 / 8),
        ),
      );
    });

    test('alpha needs a format that has it, a clip needs alpha', () {
      expect(() => OutputSpec(alpha: true), throwsAssertionError);
      expect(
        () => OutputSpec(clip: const OutputClip.ellipse()),
        throwsAssertionError,
      );
    });
  });
}
