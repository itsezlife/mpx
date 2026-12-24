import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/src/render/steps/paint_layers.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';

const _size = MediaDimensions(120, 90);
const _raster = PaintRaster(
  checkpointEvery: 4,
  looseItems: 3,
  rest: Duration(minutes: 1),
);

/// Strokes that never repeat; [erasers] says which of them erase.
List<PaintItem> _strokes(int count, {bool erasers = true, int seed = 3}) {
  final random = math.Random(seed);
  return [
    for (var i = 0; i < count; i++)
      PaintItem.stroke(
        brush: switch (i % 5) {
          4 when erasers => PaintBrush.eraser,
          1 => PaintBrush.marker,
          2 => PaintBrush.neon,
          _ => PaintBrush.pen,
        },
        color: EditColor(0xFF000000 | random.nextInt(0xFFFFFF)),
        size: 3 + random.nextDouble() * 9,
        path: StrokePath([
          for (var point = 0; point < 6; point++)
            StrokePoint(random.nextDouble() * 120, random.nextDouble() * 90),
        ]),
      ),
  ];
}

PaintItem _live(int points) => PaintItem.stroke(
  brush: PaintBrush.pen,
  color: const EditColor(0xFFFFFFFF),
  size: 4,
  path: StrokePath([
    for (var i = 0; i < points; i++) StrokePoint(5.0 + i, 40 + i % 3),
  ]),
);

void main() {
  late PaintLayers layers;

  PaintLayers create([PaintRaster raster = _raster]) {
    final layers = PaintLayers(
      RenderScope(sourceSize: _size, pixels: _size, paintRaster: raster),
    );
    addTearDown(layers.dispose);
    return layers;
  }

  setUp(() => layers = create());

  Future<PixelImage> draw(PaintLayers layers, List<PaintItem> items) async {
    final recorder = ui.PictureRecorder();
    layers.paint(ui.Canvas(recorder), items);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(_size.width, _size.height);
    picture.dispose();
    try {
      return await PixelImage.read(image);
    } finally {
      image.dispose();
    }
  }

  /// Draws [items] on the used layers and expects what new ones draw.
  Future<void> expectFresh(List<PaintItem> items, String reason) async {
    final used = await draw(layers, items);
    final fresh = await draw(create(), items);
    var worst = 0;
    for (var i = 0; i < used.rgba.length; i++) {
      worst = math.max(worst, (used.rgba[i] - fresh.rgba[i]).abs());
    }
    // An image holds 8 bits a channel, premultiplied: a see-through edge
    // over another loses a step or two.
    expect(worst, lessThanOrEqualTo(4), reason: reason);
  }

  test('what is drawn once is drawn as strokes: nothing is folded', () async {
    await draw(layers, _strokes(40));

    expect(layers.foldedItems, 0);
  });

  test('a stroke in progress folds nothing, however long it gets', () async {
    final done = _strokes(30);
    await draw(layers, done);
    layers.settle();
    // All but the last, which an undo would take.
    expect(layers.foldedItems, 29);

    for (var points = 1; points <= 100; points++) {
      await draw(layers, [...done, _live(points)]);
    }
    expect(layers.foldedItems, 29);

    // Let go of, it leaves one more to fold.
    layers.settle();
    expect(layers.foldedItems, 30);
  });

  test('a finger that rests on a stroke does not fold it', () async {
    final done = _strokes(6);
    await draw(layers, [...done, _live(10)]);
    layers.settle();
    expect(layers.foldedItems, 6);

    await draw(layers, [...done, _live(11)]);
    layers.settle();
    expect(layers.foldedItems, 6);
  });

  test('strokes without a pause between them are folded once there are too '
      'many', () async {
    final done = _strokes(12);
    final folded = <int>[];
    for (var count = 1; count <= 12; count++) {
      await draw(layers, done.sublist(0, count));
      folded.add(layers.foldedItems);
    }

    expect(folded, [0, 0, 0, 0, 4, 4, 4, 4, 8, 8, 8, 8]);
  });

  test(
    'an undo folds nothing, and a longer one starts from a checkpoint',
    () async {
      final done = _strokes(30);
      await draw(layers, done);
      layers.settle();
      final before = layers.foldedItems;

      await draw(layers, done.sublist(0, 29));
      expect(layers.foldedItems, before);

      // From the checkpoint at 24.
      await draw(layers, done.sublist(0, 26));
      expect(layers.foldedItems, before);
      layers.settle();
      expect(layers.foldedItems, before + 1);
    },
  );

  test('however the strokes came, the picture is the same', () async {
    final done = _strokes(40);
    for (var count = 1; count <= 40; count++) {
      if (count % 7 == 0) layers.settle();
      await expectFresh(done.sublist(0, count), 'stroke $count');
    }
    layers.settle();
    for (final count in const [39, 38, 33, 32, 30, 12, 13, 5, 0, 1]) {
      await expectFresh(done.sublist(0, count), 'back to $count');
      if (count.isEven) layers.settle();
    }
    await expectFresh([
      ...done.sublist(0, 3),
      ..._strokes(9, seed: 8),
    ], 'other');
  });

  test('a shape changed under others is drawn with them, over what lies '
      'below; the rest is not drawn again', () async {
    PaintItem shape(double radius) => PaintItem.figure(
      kind: FigureKind.ellipse,
      box: ShapeBox(
        center: SourcePoint(60, 45),
        radiusX: radius,
        radiusY: radius,
      ),
      color: const EditColor(0xFF00FF00),
      thickness: 3,
      filled: true,
    );
    for (final erasers in const [false, true]) {
      layers = create();
      final below = _strokes(10);
      final above = _strokes(8, seed: 6, erasers: erasers);
      await draw(layers, [...below, shape(10), ...above]);
      layers.settle();
      await draw(layers, [...below, shape(11), ...above]);
      layers.settle();
      final folded = layers.foldedItems;

      for (var radius = 12.0; radius < 40; radius++) {
        await expectFresh([...below, shape(radius), ...above], '$radius');
      }
      expect(layers.foldedItems, folded, reason: 'erasers: $erasers');
    }
  });

  test('images are no larger than the policy\'s, and the picture stays in '
      'place', () async {
    layers = create(const PaintRaster(maxSide: 60, rest: Duration(minutes: 1)));
    final square = PaintItem.figure(
      kind: FigureKind.rectangle,
      box: ShapeBox(center: SourcePoint(60, 45), radiusX: 20, radiusY: 20),
      color: const EditColor(0xFFFFFFFF),
      thickness: 0,
      filled: true,
    );
    final items = [square, _live(1)];
    await draw(layers, items);
    layers.settle();
    expect(layers.foldedItems, 1);

    final pixels = await draw(layers, items);
    expect(pixels.rgba[(45 * 120 + 42) * 4 + 3], 255);
    expect(pixels.rgba[(45 * 120 + 78) * 4 + 3], 255);
    expect(pixels.rgba[(45 * 120 + 36) * 4 + 3], 0);
    expect(pixels.rgba[(45 * 120 + 84) * 4 + 3], 0);
  });

  test('no two images meet as shaders without a draw between them that the '
      'engine gets', () {
    PaintItem green(double radius) => PaintItem.figure(
      kind: FigureKind.ellipse,
      box: ShapeBox(
        center: SourcePoint(60, 45),
        radiusX: radius,
        radiusY: radius,
      ),
      color: const EditColor(0xFF00FF00),
      thickness: 3,
      filled: true,
    );
    final scope = RenderScope(
      sourceSize: _size,
      pixels: _size,
      paintRaster: _raster,
    );
    final layers = PaintLayers(scope);
    addTearDown(layers.dispose);
    final source = scope.rasterize((canvas) {});
    addTearDown(source.dispose);
    final below = _strokes(10);
    final above = _strokes(8, seed: 6, erasers: false);
    final ignored = ui.Canvas(ui.PictureRecorder());
    layers
      ..paint(ignored, [...below, green(10), ...above])
      ..settle()
      ..paint(ignored, [...below, green(11), ...above])
      ..settle();

    final canvas = TestRecordingCanvas();
    scope.paintImage(canvas, source);
    layers.paint(canvas, [...below, green(12), ...above]);

    var images = 0;
    var follows = false;
    for (final RecordedInvocation(:invocation) in canvas.invocations) {
      if (invocation.memberName != #drawRect) continue;
      final [rect as ui.Rect, paint as ui.Paint] =
          invocation.positionalArguments;
      final isImage = paint.shader is ui.ImageShader;
      if (isImage) {
        expect(follows, isFalse);
        images++;
      }
      if (isImage || !rect.isEmpty) follows = isImage;
    }
    // The source, what lies below the shape, what lies above.
    expect(images, 3);
  });

  test('a rest folds by itself, but not once it is disposed', () async {
    const raster = PaintRaster(rest: Duration(milliseconds: 10));
    final rested = create(raster);
    final disposed = create(raster);
    final canvas = ui.Canvas(ui.PictureRecorder());
    rested.paint(canvas, _strokes(6));
    disposed
      ..paint(canvas, _strokes(6))
      ..dispose();
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(rested.foldedItems, 5);
    expect(disposed.foldedItems, 0);
  });
}
