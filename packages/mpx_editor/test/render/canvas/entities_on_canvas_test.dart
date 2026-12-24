import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../render_fixtures.dart';
import 'canvas_harness.dart';

void main() {
  testWidgets('fingers on the canvas move an entity of the picture, or zoom', (
    tester,
  ) async {
    final preview = await tester.preview();
    final tool = EntitiesController(
      source: RenderFixtures.size,
      policy: EntitiesPolicy.$Android,
      part: EntitiesPart([
        EditEntity$Text(
          id: const EntityId('text'),
          placement: EntityPlacement(center: SourcePoint(20, 15)),
          text: 'X',
          style: EntityTextStyle.plain,
          color: const EditColor(0xFFFFFFFF),
          typeface: const TypefaceKey('default'),
          align: EntityTextAlign.center,
          size: 1 / 8,
          maxWidth: 70,
        ),
      ]),
    );
    addTearDown(tool.dispose);
    void follow() =>
        preview.recipe = RenderFixtures.recipe(entities: tool.value.part);
    tool.addListener(follow);
    follow();
    final canvas = EditCanvasController(frame: preview.frame, tool: tool);
    addTearDown(canvas.dispose);
    // Five logical pixels for one of the picture, which is 50 from the top.
    await tester.show(EditCanvas(controller: canvas, preview: preview));
    expect((await tester.shot()).letterAt(100, 125), 'W');

    // To 6 from the middle after the slop: it snaps there.
    final finger = await tester.startGesture(tester.at(100, 125));
    for (var i = 0; i < 22; i++) {
      await finger.moveBy(const Offset(5, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tool.value.phase, const EntitiesPhase$Moving(EntityGrip.drag));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(tool.value.part!.entities.single.placement.center.x, 40);
    final shot = await tester.shot();
    expect(shot.letterAt(200, 125), 'W');
    expect(shot.letterAt(100, 125), 'R');

    tool.select(null);
    final one = await tester.startGesture(tester.at(200, 125), pointer: 7);
    final other = await tester.startGesture(tester.at(300, 125), pointer: 8);
    await one.moveBy(const Offset(-60, 0));
    await other.moveBy(const Offset(60, 0));
    await tester.pump();
    expect(canvas.view.value!.zoom, greaterThan(1));
    await one.up();
    await other.up();
    await tester.pumpAndSettle();
    expect(tool.value.selected, isNull);
    expect(tool.value.part!.entities.single.placement.center.x, 40);
  });
}
