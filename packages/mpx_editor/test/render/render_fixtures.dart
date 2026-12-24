import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

/// What the tests of the render draw and how they look at it, for the steps'
/// tests too.
abstract final class RenderFixtures {
  /// The size of [quarters].
  static const MediaDimensions size = MediaDimensions(80, 60);

  /// Four flat quarters, so that every turn and mirror looks different:
  ///
  /// ```text
  /// R G
  /// B Y
  /// ```
  static ui.Image quarters({double scale = 1}) =>
      draw(size, scale: scale, (canvas) {
        void quarter(double x, double y, ui.Color color) => canvas.drawRect(
          ui.Rect.fromLTWH(x, y, 40, 30),
          ui.Paint()
            ..isAntiAlias = false
            ..color = color,
        );
        quarter(0, 0, const ui.Color(0xFFFF0000));
        quarter(40, 0, const ui.Color(0xFF00FF00));
        quarter(0, 30, const ui.Color(0xFF0000FF));
        quarter(40, 30, const ui.Color(0xFFFFFF00));
      });

  /// An image of [size] times [scale] that [paint] draws in units of [size].
  static ui.Image draw(
    MediaDimensions size,
    void Function(ui.Canvas canvas) paint, {
    double scale = 1,
  }) {
    final recorder = ui.PictureRecorder();
    paint(ui.Canvas(recorder)..scale(scale));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (size.width * scale).round(),
      (size.height * scale).round(),
    );
    picture.dispose();
    return image;
  }

  /// A recipe over [quarters].
  static EditRecipe recipe({
    GeometryPart? geometry,
    AdjustPart? adjust,
    PaintPart? paint,
    EntitiesPart? entities,
    CutoutPart? cutout,
  }) => EditRecipe(
    source: const RecipeSource(size),
    geometry: geometry,
    adjust: adjust,
    paint: paint,
    entities: entities,
    cutout: cutout,
  );

  /// The pixels of the still of [recipe] over [quarters]. The encoder is a
  /// fake that loses nothing.
  static Future<PixelImage> still(
    EditRecipe recipe, {
    OutputSpec output = const OutputSpec(),
    RenderContent content = const RenderContent(),
  }) async {
    final image = quarters();
    try {
      final still = await EditRender.still(
        source: EditSource.image(image),
        recipe: recipe,
        output: output,
        encoder: FakePixelEncoder(),
        content: content,
      );
      return FakePixelEncoder.decode(still.bytes!);
    } finally {
      image.dispose();
    }
  }

  /// The pixels [preview] shows, at the size of its result.
  static Future<PixelImage> shown(
    EditPreview preview, {
    OutputClip? clip,
  }) async {
    final size = preview.frame.size;
    final image = draw(
      MediaDimensions(size.width.round(), size.height.round()),
      (canvas) => preview.paint(canvas, size, clip: clip),
    );
    try {
      return await PixelImage.read(image);
    } finally {
      image.dispose();
    }
  }
}

/// Reads single pixels.
extension PixelProbe on PixelImage {
  /// Red, green, blue and alpha at [x], [y].
  List<int> at(int x, int y) =>
      rgba.sublist((y * size.width + x) * 4, (y * size.width + x) * 4 + 4);

  /// The colour at [x], [y] as a letter: `R`, `G`, `B`, `Y`, `W` for white,
  /// `-` for nothing, `?` for anything else.
  String letterAt(int x, int y) => switch (at(x, y)) {
    [255, 0, 0, 255] => 'R',
    [0, 255, 0, 255] => 'G',
    [0, 0, 255, 255] => 'B',
    [255, 255, 0, 255] => 'Y',
    [255, 255, 255, 255] => 'W',
    [0, 0, 0, 0] => '-',
    _ => '?',
  };

  /// The middles of the four quarters, row by row: `RG/BY` for the source.
  String get quarters {
    final (left, right) = (size.width ~/ 4, size.width * 3 ~/ 4);
    final (top, bottom) = (size.height ~/ 4, size.height * 3 ~/ 4);
    return '${letterAt(left, top)}${letterAt(right, top)}/'
        '${letterAt(left, bottom)}${letterAt(right, bottom)}';
  }

  /// The four corner pixels, row by row.
  String get corners {
    final (right, bottom) = (size.width - 1, size.height - 1);
    return '${letterAt(0, 0)}${letterAt(right, 0)}/'
        '${letterAt(0, bottom)}${letterAt(right, bottom)}';
  }
}

/// Goldens of rendered pixels.
///
/// Not `matchesGoldenFile`: that belongs to a widget test's fake time, and a
/// render needs real time for its images. The comparator is the same, so a
/// test still calls `useGoldenBaselines`.
abstract final class RenderGoldens {
  /// Compares [pixels] with `goldens/<name>.png` beside the test, or writes it
  /// under `--update-goldens`.
  static Future<void> expectMatch(PixelImage pixels, String name) async {
    final golden = Uri.parse('goldens/$name.png');
    final png = await _png(pixels);
    if (autoUpdateGoldenFiles) return goldenFileComparator.update(golden, png);
    expect(await goldenFileComparator.compare(png, golden), isTrue);
  }

  static Future<Uint8List> _png(PixelImage pixels) async {
    final descriptor = ui.ImageDescriptor.raw(
      await ui.ImmutableBuffer.fromUint8List(pixels.rgba),
      width: pixels.size.width,
      height: pixels.size.height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await descriptor.instantiateCodec();
    final image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    codec.dispose();
    descriptor.dispose();
    return png!.buffer.asUint8List();
  }
}

/// The check of a step that is not built yet; its ticket puts its own tests
/// in place.
abstract final class UnbuiltEdit {
  /// Expects the still of [recipe] to fail and the preview to draw the rest
  /// and say why.
  static Future<void> expectRefused(EditRecipe recipe) async {
    final refused = isA<EditRenderFailed>().having(
      (error) => error.code,
      'code',
      EditRenderFailed.unsupportedEdit,
    );
    await expectLater(RenderFixtures.still(recipe), throwsA(refused));

    final image = RenderFixtures.quarters();
    addTearDown(image.dispose);
    final preview = await EditPreview.load(
      EditSource.image(image),
      recipe: recipe,
      maxSide: 80,
    );
    addTearDown(preview.dispose);
    expect(preview.failure, refused);
    expect((await RenderFixtures.shown(preview)).quarters, 'RG/BY');
  }
}
