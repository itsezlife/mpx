import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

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
}
