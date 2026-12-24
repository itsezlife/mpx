import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/src/render/cutout_mask.dart';

import '../render_fixtures.dart';

const _alpha = OutputSpec(format: StillFormat.png, alpha: true);

MaskStroke _line(MaskMode mode, double y, {double size = 10}) => MaskStroke(
  mode: mode,
  size: size,
  path: StrokePath([StrokePoint(-10, y), StrokePoint(90, y)]),
);

void main() {
  final mask = RecipeAssetId('mask.png');
  late RenderContent content;

  /// A mask of [subjects] in a still of [size].
  Future<Uint8List> maskOf(
    List<SegmentedInstance> subjects, {
    MediaDimensions size = RenderFixtures.size,
    double blur = 0,
    double contrast = 1,
  }) => CutoutMask.encode(size, subjects, blur: blur, contrast: contrast);

  Future<void> useMask(Uint8List bytes) async =>
      content = RenderContent(asset: (_) => EditSource.bytes(bytes));

  setUp(() async {
    // The left half.
    await useMask(await maskOf([FakeSubjectSegmenter.rectangle(0, 0, 40, 60)]));
  });

  Future<PixelImage> still(CutoutPart part, {GeometryPart? geometry}) =>
      RenderFixtures.still(
        RenderFixtures.recipe(cutout: part, geometry: geometry),
        output: _alpha,
        content: content,
      );

  test('the base mask alone stays, to the last pixel', () async {
    final cut = await still(CutoutPart(baseMask: mask));
    expect(cut.quarters, 'R-/B-');
    expect(cut.letterAt(39, 10), 'R');
    expect(cut.letterAt(40, 10), '-');
    expect(cut.corners, 'R-/B-');
  });

  test('the strokes go over it in their order', () async {
    CutoutPart part(List<MaskStroke> strokes) =>
        CutoutPart(baseMask: mask, strokes: strokes);

    final erased = await still(part([_line(MaskMode.erase, 15)]));
    expect(erased.quarters, '--/B-');
    expect(erased.letterAt(20, 25), 'R');

    final restored = await still(
      part([_line(MaskMode.erase, 15), _line(MaskMode.restore, 15)]),
    );
    expect(restored.quarters, 'RG/B-');
    final other = await still(
      part([_line(MaskMode.restore, 15), _line(MaskMode.erase, 15)]),
    );
    expect(other.quarters, '--/B-');
  });

  test('without a base mask the whole picture is what is worked', () async {
    final cut = await still(CutoutPart(strokes: [_line(MaskMode.erase, 45)]));
    expect(cut.quarters, 'RG/--');
  });

  test('it takes the paint too, and the crop comes after', () async {
    final cut = await RenderFixtures.still(
      RenderFixtures.recipe(
        cutout: CutoutPart(baseMask: mask),
        paint: PaintPart([
          PaintItem.stroke(
            brush: PaintBrush.pen,
            color: const EditColor(0xFFFFFFFF),
            size: 10,
            path: StrokePath([StrokePoint(0, 15), StrokePoint(80, 15)]),
          ),
        ]),
        geometry: GeometryPart(
          center: SourcePoint(40, 30),
          size: SourceSize(80, 60),
          mirrored: true,
        ),
      ),
      output: _alpha,
      content: content,
    );
    expect(cut.quarters, '-W/-B');
  });

  test('where the output has no alpha, what is cut away is white', () async {
    final cut = await RenderFixtures.still(
      RenderFixtures.recipe(cutout: CutoutPart(baseMask: mask)),
      content: content,
    );
    expect(cut.quarters, 'RW/BW');
  });

  group('the outline', () {
    // 40 / 1080 of the shorter side at the widest.
    const dimensions = MediaDimensions(1000, 1000);
    const center = 500;

    Future<PixelImage> outlined(
      double outline, {
      int? maxSide,
      GeometryPart? geometry,
    }) async {
      await useMask(
        await maskOf([
          FakeSubjectSegmenter.rectangle(300, 300, 400, 400),
        ], size: dimensions),
      );
      final red = RenderFixtures.draw(
        dimensions,
        (canvas) =>
            canvas.drawColor(const ui.Color(0xFFFF0000), ui.BlendMode.src),
      );
      addTearDown(red.dispose);
      final still = await EditRender.still(
        source: EditSource.image(red),
        recipe: EditRecipe(
          source: const RecipeSource(dimensions),
          geometry: geometry,
          cutout: CutoutPart(baseMask: mask, outline: outline),
        ),
        output: OutputSpec(
          maxSide: maxSide ?? 1000,
          format: StillFormat.png,
          alpha: true,
        ),
        encoder: FakePixelEncoder(),
        content: content,
      );
      return FakePixelEncoder.decode(still.bytes!);
    }

    /// How far a row through the middle is outline: up to the red.
    int whiteLeft(PixelImage image) {
      final y = image.size.height ~/ 2;
      return [
        for (var x = 0; x < image.size.width ~/ 2; x++)
          if (image.at(x, y) case [
            _,
            final green,
            _,
            final alpha,
          ] when alpha > 127 && green > 127)
            x,
      ].length;
    }

    test('is white, as wide as it says, all around and round at a '
        'corner', () async {
      final image = await outlined(1);
      const width = 1000 * 40 / 1080;
      expect(image.letterAt(center, center), 'R');
      expect(image.letterAt(300, center), 'R');
      expect(image.letterAt(298, center), 'W');
      expect(whiteLeft(image), closeTo(width, 1.5));
      expect(
        [
          for (var x = 0; x < 300; x++)
            if (image.at(x, center)[3] case > 5 && < 250) x,
        ],
        hasLength(lessThan(4)),
        reason: 'a clean edge',
      );
      expect(image.letterAt(center, 299 - width.floor() + 2), 'W');
      expect(image.at(center, 299 - width.ceil() - 2)[3], 0);

      // Along the diagonal it is as far as along a side.
      int reach(int index) => image.at(300 - index, 300 - index)[3];
      const diagonal = width / 1.4142;
      expect(reach(diagonal.floor() - 2), 255);
      expect(reach(diagonal.ceil() + 2), 0);
      // Nothing is left open between.
      for (var index = 1; index < diagonal - 2; index++) {
        expect(reach(index), 255, reason: '$index');
      }
    });

    test('goes with its width', () async {
      expect(whiteLeft(await outlined(0.5)), closeTo(18.5, 1.5));
      expect(whiteLeft(await outlined(0.1)), closeTo(3.7, 1.5));
    });

    test('is the same part of a smaller result, and of a crop', () async {
      expect(whiteLeft(await outlined(1, maxSide: 500)), closeTo(18.5, 1.5));
      final cropped = await outlined(
        1,
        geometry: GeometryPart(
          center: SourcePoint(500, 500),
          size: SourceSize(600, 600),
        ),
      );
      expect(whiteLeft(cropped), closeTo(600 * 40 / 1080, 1.5));
    });
  });

  group('the edge of a mask', () {
    Future<List<int>> row({required double blur, double contrast = 1}) async {
      final bytes = await maskOf(
        [FakeSubjectSegmenter.rectangle(100, 0, 100, 200)],
        size: const MediaDimensions(200, 200),
        blur: blur,
        contrast: contrast,
      );
      final image = (await EditSource.bytes(bytes).load((size) => size)).image;
      final pixels = await PixelImage.read(image);
      image.dispose();
      expect(pixels.at(150, 100)[3], 255);
      return [for (var x = 0; x < 200; x++) pixels.at(x, 100)[0]];
    }

    test(
      'is hard, soft, or soft and drawn together about its middle',
      () async {
        int between(List<int> row) =>
            row.where((value) => value > 5 && value < 250).length;
        final hard = await row(blur: 0);
        expect(hard.sublist(98, 102), [0, 0, 255, 255]);
        final soft = await row(blur: 0.02);
        expect(between(soft), greaterThan(10));
        final drawn = await row(blur: 0.02, contrast: 6.6);
        expect(between(drawn), inInclusiveRange(1, 5));
        expect(drawn[99] + drawn[100], closeTo(255, 12), reason: 'not moved');
        expect(drawn.first, 0);
        expect(drawn.last, 255);
      },
    );

    test('two subjects are one mask', () async {
      await useMask(
        await maskOf([
          FakeSubjectSegmenter.rectangle(0, 0, 40, 30),
          FakeSubjectSegmenter.rectangle(40, 30, 40, 30),
        ]),
      );
      expect((await still(CutoutPart(baseMask: mask))).quarters, 'R-/-Y');
    });
  });

  test('a preview shows what is cut away while it is told to; the still '
      'never', () async {
    final image = RenderFixtures.quarters();
    addTearDown(image.dispose);
    final preview = await EditPreview.load(
      EditSource.image(image),
      recipe: RenderFixtures.recipe(cutout: CutoutPart(baseMask: mask)),
      maxSide: 80,
      content: content,
    );
    addTearDown(preview.dispose);
    while (!preview.isSettled) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect((await RenderFixtures.shown(preview)).quarters, 'R-/B-');
    preview.ghost = 0.5;
    final ghostly = await RenderFixtures.shown(preview);
    expect(ghostly.letterAt(20, 15), 'R');
    expect(ghostly.at(60, 15)[3], closeTo(128, 2));
  });

  test('many strokes, folded, are as many drawn once', () async {
    final strokes = [
      for (var i = 0; i < 40; i++)
        _line(i.isEven ? MaskMode.erase : MaskMode.restore, i * 1.5, size: 3),
    ];
    final once = await still(CutoutPart(baseMask: mask, strokes: strokes));

    final image = RenderFixtures.quarters();
    addTearDown(image.dispose);
    final preview = await EditPreview.load(
      EditSource.image(image),
      maxSide: 80,
      content: content,
    );
    addTearDown(preview.dispose);
    for (var count = 1; count <= strokes.length; count++) {
      preview.recipe = RenderFixtures.recipe(
        cutout: CutoutPart(baseMask: mask, strokes: strokes.take(count)),
      );
      await RenderFixtures.shown(preview);
      if (count == 1) {
        while (!preview.isSettled) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
      }
    }
    final grown = await RenderFixtures.shown(preview);
    for (var y = 0; y < 60; y++) {
      for (final x in [10, 39, 40, 70]) {
        for (final (channel, value) in grown.at(x, y).indexed) {
          expect(value, closeTo(once.at(x, y)[channel], 6), reason: '$x, $y');
        }
      }
    }
  });

  test('a mask file that is gone fails the still', () async {
    content = const RenderContent();
    await expectLater(
      still(CutoutPart(baseMask: mask)),
      throwsA(
        isA<EditRenderFailed>().having(
          (error) => error.code,
          'code',
          EditRenderFailed.missingAsset,
        ),
      ),
    );
  });
}
