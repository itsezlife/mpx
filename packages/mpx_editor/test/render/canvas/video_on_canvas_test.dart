import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../geometry_cases.dart';
import '../render_fixtures.dart';
import 'canvas_harness.dart';

/// A video on the canvas: its moving picture, a widget, lies where a photo of
/// the same size does, under what the preview draws.
void main() {
  const quarters = Column(
    children: [
      Expanded(
        child: Row(
          children: [
            Expanded(child: SizedBox.expand(child: _Flat(0xFFFF0000))),
            Expanded(child: SizedBox.expand(child: _Flat(0xFF00FF00))),
          ],
        ),
      ),
      Expanded(
        child: Row(
          children: [
            Expanded(child: SizedBox.expand(child: _Flat(0xFF0000FF))),
            Expanded(child: SizedBox.expand(child: _Flat(0xFFFFFF00))),
          ],
        ),
      ),
    ],
  );

  FakeVideoSurface surfaceOf() {
    final surface = FakeVideoSurface(
      size: RenderFixtures.size,
      effects: FakeVideoEffectChain(),
      picture: quarters,
    );
    addTearDown(surface.release);
    return surface;
  }

  Future<EditCanvasController> show(
    WidgetTester tester,
    EditPreview preview, {
    CanvasTool? tool,
    OutputClip? clip,
    (VideoSurface, {bool isShown})? excerpt,
  }) async {
    final canvas = EditCanvasController(
      frame: preview.frame,
      tool: tool,
      policy: EditCanvasPolicy.$Mobile,
    );
    addTearDown(canvas.dispose);
    await tester.show(
      EditCanvas(
        key: UniqueKey(),
        controller: canvas,
        preview: preview,
        padding: const EdgeInsets.only(bottom: 40),
        clip: clip,
        excerpt: excerpt,
      ),
    );
    return canvas;
  }

  EditPreview videoOf(EditRecipe recipe, {FakeVideoSurface? surface}) {
    final preview = EditPreview.video(
      surface ?? surfaceOf(),
      recipe: recipe,
      maxSide: 80,
    );
    addTearDown(preview.dispose);
    return preview;
  }

  // The share of pixels that differ: the photo's quarters run into each other
  // over an enlarged pixel, the widget's do not.
  double apart(PixelImage a, PixelImage b) {
    var apart = 0;
    for (var i = 0; i < a.rgba.length; i += 4) {
      for (var channel = 0; channel < 4; channel++) {
        if ((a.rgba[i + channel] - b.rgba[i + channel]).abs() > 8) {
          apart++;
          break;
        }
      }
    }
    return apart / (a.rgba.length / 4);
  }

  for (final entry in geometryCases) {
    testWidgets('lies as a photo does: ${entry.name}', (tester) async {
      final recipe = RenderFixtures.recipe(geometry: entry.geometry);
      await show(tester, await tester.preview(recipe: recipe));
      final photo = await tester.shot();

      await show(tester, videoOf(recipe));
      expect(find.byKey(FakeVideoSurface.pictureKey), findsOneWidget);
      expect(apart(await tester.shot(), photo), lessThan(0.04));
    });
  }

  testWidgets('an excerpt fills the place of the finished picture, over it or '
      'unseen beneath', (tester) async {
    final recipe = RenderFixtures.recipe(
      geometry: GeometryPart(
        center: SourcePoint(0.25, 0.25),
        size: SourceSize(0.5, 0.25),
      ),
    );
    FakeVideoSurface excerptOf() {
      final surface = FakeVideoSurface(
        size: RenderFixtures.size,
        picture: const SizedBox.expand(child: _Flat(0xFF00FFFF)),
      );
      addTearDown(surface.release);
      return surface;
    }

    await show(tester, videoOf(recipe));
    final alone = await tester.shot();
    await show(tester, videoOf(recipe), excerpt: (excerptOf(), isShown: false));
    expect(find.byKey(FakeVideoSurface.pictureKey), findsNWidgets(2));
    expect(apart(await tester.shot(), alone), 0);

    await show(tester, videoOf(recipe), excerpt: (excerptOf(), isShown: true));
    final over = await tester.shot();
    // The place has the excerpt's colour, all else is as it was.
    for (var i = 0; i < over.rgba.length; i += 4) {
      final isPlace = alone.rgba[i] == 0xFF && alone.rgba[i + 2] == 0;
      final isExcerpt = over.rgba[i] == 0 && over.rgba[i + 1] == 0xFF;
      expect(isExcerpt, isPlace, reason: 'pixel ${i ~/ 4}');
    }
  });

  testWidgets('is cut to the shape of the output', (tester) async {
    for (final clip in const [
      OutputClip.ellipse(),
      OutputClip.roundedRect(1 / 4),
    ]) {
      await show(tester, await tester.preview(), clip: clip);
      final photo = await tester.shot();
      await show(tester, videoOf(RenderFixtures.recipe()), clip: clip);
      expect(apart(await tester.shot(), photo), lessThan(0.04));
    }
  });

  testWidgets('a crop has the whole of it, and it follows the frame', (
    tester,
  ) async {
    final preview = videoOf(RenderFixtures.recipe());
    final crop = CropController(
      source: RenderFixtures.size,
      kind: EditSourceKind.video,
    );
    addTearDown(crop.dispose);
    crop.addListener(() {
      preview.recipe = preview.recipe.withGeometry(crop.value.geometry);
    });
    final canvas = await show(tester, preview, tool: crop);
    final before = await tester.shot();
    expect(before.letterAt(100, 80), 'R');

    crop.turn();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final after = await tester.shot();
    // A quarter turn puts another corner there.
    expect(after.letterAt(150, 100), isNot('R'));
    // To let the canvas go before the crop.
    canvas.tool = null;
  });

  testWidgets('a pinch zooms the video with what lies over it', (tester) async {
    final canvas = await show(tester, videoOf(RenderFixtures.recipe()));
    final first = await tester.startGesture(tester.at(180, 180), pointer: 11);
    final second = await tester.startGesture(tester.at(220, 180), pointer: 12);
    await first.moveTo(tester.at(100, 180));
    await second.moveTo(tester.at(300, 180));
    await tester.pump();

    expect(canvas.view.value!.zoom, greaterThan(1.5));
    // Under the bar now, where nothing was.
    expect((await tester.shot()).letterAt(100, 390), 'B');
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
  });

  testWidgets('its widget is built once, however it moves', (tester) async {
    var builds = 0;
    final surface = FakeVideoSurface(
      size: RenderFixtures.size,
      picture: Builder(
        builder: (context) {
          builds++;
          return const _Flat(0xFFFF0000);
        },
      ),
    );
    addTearDown(surface.release);
    final preview = videoOf(RenderFixtures.recipe(), surface: surface);
    await show(tester, preview);
    for (final entry in geometryCases) {
      preview.recipe = preview.recipe.withGeometry(entry.geometry);
      await tester.pump();
    }
    expect(builds, 1);
  });

  testWidgets('the frame read covers it once its colours change', (
    tester,
  ) async {
    final surface = surfaceOf();
    final preview = videoOf(RenderFixtures.recipe(), surface: surface);
    await tester.runAsync(pumpEventQueue);
    await show(tester, preview);
    expect((await tester.shot()).letterAt(100, 80), 'R');

    await tester.runAsync(() async {
      preview.recipe = preview.recipe.withAdjust(
        AdjustPart(values: const {AdjustTool.fade: 0.5}),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    // The fake's frames are not its picture.
    expect((await tester.shot()).letterAt(100, 80), isNot('R'));

    surface
      ..play()
      ..advance(const Duration(seconds: 1));
    await tester.pump();
    expect((await tester.shot()).letterAt(100, 80), 'R');
  });
}

class _Flat extends StatelessWidget {
  const _Flat(this.color);

  final int color;

  @override
  Widget build(BuildContext context) =>
      SizedBox.expand(child: ColoredBox(color: Color(color)));
}
