import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../../paint/paint_driver.dart';
import '../render_fixtures.dart';
import 'canvas_harness.dart';

void main() {
  testWidgets('on the canvas one finger draws and two zoom, without a trace of '
      'the first; the paint keeps its size on screen', (tester) async {
    final preview = await tester.preview();
    final paint = PaintController(
      source: RenderFixtures.size,
      policy: PaintPolicy.$IOS,
      tools: {
        PaintBrush.pen: PaintTool(color: const EditColor(0xFF000000), size: 1),
      },
    );
    addTearDown(paint.dispose);
    final steps = <PaintEvent>[];
    paint
      ..addEventListener(steps.add)
      ..addListener(() {
        preview.recipe = RenderFixtures.recipe(paint: paint.value.paint);
      });
    final canvas = EditCanvasController(frame: preview.frame, tool: paint);
    addTearDown(canvas.dispose);
    await tester.show(EditCanvas(controller: canvas, preview: preview));

    final finger = await tester.startGesture(tester.at(50, 125));
    for (var i = 0; i < 20; i++) {
      await finger.moveBy(const Offset(5, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    // Seen before the finger lifts.
    expect((await tester.shot()).at(100, 125), [0, 0, 0, 255]);
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
    expect(steps, hasLength(1));
    expect((await tester.shot()).at(100, 125), [0, 0, 0, 255]);
    final drawn = paint.value.paint!;

    final one = await tester.startGesture(tester.at(200, 125), pointer: 7);
    await one.moveBy(const Offset(-20, 0));
    expect(paint.value.paint!.items, hasLength(2));
    final other = await tester.startGesture(tester.at(300, 125), pointer: 8);
    expect(paint.value.paint, drawn);
    await one.moveBy(const Offset(-60, 0));
    await other.moveBy(const Offset(60, 0));
    await tester.pump();
    final zoom = canvas.view.value!.zoom;
    expect(zoom, greaterThan(1));
    await one.up();
    await other.up();
    await tester.pumpAndSettle();
    expect(paint.value.paint, drawn);
    expect(steps, hasLength(1));

    await tester.tapAt(tester.at(200, 125));
    await tester.pump(const Duration(seconds: 1));
    final [first as PaintItem$Stroke, second as PaintItem$Stroke] =
        paint.value.paint!.items;
    final zoomed = canvas.view.value!.zoom;
    expect(second.size, closeTo(first.size / zoomed, first.size * 0.02));
    // The rest after which finished strokes are kept as an image.
    await tester.pump(const Duration(seconds: 1));
  });

  Future<PaintController> mount(
    WidgetTester tester,
    PaintPolicy policy, {
    PaintBrush brush = PaintBrush.pen,
  }) async {
    final preview = await tester.preview();
    final paint = PaintController(
      source: RenderFixtures.size,
      policy: policy,
      brush: brush,
      tools: {
        for (final brush in PaintBrush.values)
          brush: PaintTool(color: const EditColor(0xFF000000), size: 0.5),
      },
    );
    addTearDown(paint.dispose);
    paint.addListener(() {
      preview.recipe = RenderFixtures.recipe(paint: paint.value.paint);
    });
    final canvas = EditCanvasController(frame: preview.frame, tool: paint);
    addTearDown(canvas.dispose);
    await tester.show(EditCanvas(controller: canvas, preview: preview));
    return paint;
  }

  testWidgets('a finger that rests on the canvas paints all of the picture, '
      'to its corners', (tester) async {
    final paint = await mount(tester, PaintPolicy.$Android);
    final finger = await tester.startGesture(tester.at(100, 100));
    // The picture is 400 x 300, 50 from the top.
    Future<List<bool>> covered() async {
      final shot = await tester.shot();
      return [
        for (final (x, y) in const [(100, 100), (1, 51), (398, 51), (398, 348)])
          listEquals(shot.at(x, y), const [0, 0, 0, 255]),
      ];
    }

    for (var i = 0; i < 32; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 16));
    expect(await covered(), [true, false, false, false]);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(await covered(), [true, true, true, true]);
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
    expect(paint.value.paint!.items, hasLength(1));
    // Nothing goes on for a finger that is gone.
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a mouse draws straight while Shift is held', (tester) async {
    final paint = await mount(tester, PaintPolicy.$Web);
    final mouse = await tester.startGesture(
      tester.at(100, 200),
      kind: PointerDeviceKind.mouse,
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await mouse.moveTo(tester.at(200, 215));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await mouse.up();
    await tester.pump(const Duration(seconds: 1));

    final [first, last] =
        (paint.value.paint!.items.single as PaintItem$Stroke).path.points;
    expect(last.y, first.y);
    expect(last.x, 40);
  });

  testWidgets(
    'the eyedropper reads what the canvas shows: the picture with its '
    'paint, black around it',
    (tester) async {
      final preview = await tester.preview(
        recipe: RenderFixtures.recipe(
          paint: PaintPart([
            PaintItem.stroke(
              brush: PaintBrush.pen,
              color: const EditColor(0xFF123456),
              size: 10,
              path: StrokePath([StrokePoint(20, 15)]),
            ),
          ]),
        ),
      );
      final canvas = EditCanvasController(frame: preview.frame);
      addTearDown(canvas.dispose);
      Future<ColorSamples?> samples(double ratio) async =>
          (await tester.runAsync(
            () => EditCanvas.samplesOf(
              controller: canvas,
              preview: preview,
              pixelRatio: ratio,
            ).then((samples) => [samples]),
          ))!.single;

      expect(await samples(1), isNull);
      await tester.show(EditCanvas(controller: canvas, preview: preview));
      final read = (await samples(2))!;
      expect((read.width, read.height), (800, 800));
      // The picture is 400 x 300, 50 from the top.
      expect(read.at(200, 250), const EditColor(0xFF123456));
      expect(read.at(600, 250), const EditColor(0xFF00FF00));
      expect(read.at(200, 40), const EditColor(0xFF000000));
    },
  );

  test('an arrow\'s head grows into the one that stays: no jump at the '
      'end', () async {
    final paint = PaintController(
      source: RenderFixtures.size,
      policy: PaintPolicy.$Android,
      brush: PaintBrush.arrow,
      tools: {
        PaintBrush.arrow: PaintTool(
          color: const EditColor(0x80000000),
          size: 0.8,
        ),
      },
    )..viewChanged(PaintDriver.viewOf(RenderFixtures.size, scale: 5));
    addTearDown(paint.dispose);
    paint.pointerDown(const CanvasPointer(1, Offset(100, 150)));
    for (var i = 1; i <= 20; i++) {
      paint.pointerMove(
        CanvasPointer(
          1,
          Offset(100.0 + i * 10, 150),
          time: Duration(milliseconds: 8 * i),
        ),
      );
    }
    Future<PixelImage> shown() => RenderFixtures.still(
      RenderFixtures.recipe(paint: paint.value.paint),
      output: const OutputSpec(maxSide: 320, upscale: true),
    );

    final line = await shown();
    paint
      ..pointerUp(const CanvasPointer(1, Offset(300, 150)))
      ..advance(const Duration(milliseconds: 230));
    final almost = await shown();
    expect(paint.value.isReady, isFalse);
    paint.advance(const Duration(milliseconds: 20));
    expect(paint.value.isReady, isTrue);
    final arrow = await shown();

    int differing(PixelImage a, PixelImage b) {
      var count = 0;
      for (var i = 0; i < a.rgba.length; i++) {
        if ((a.rgba[i] - b.rgba[i]).abs() > 24) count++;
      }
      return count;
    }

    expect(differing(line, arrow), greaterThan(500));
    expect(differing(almost, arrow), lessThan(20));
  });
}
