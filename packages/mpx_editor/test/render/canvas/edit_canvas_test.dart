import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../render_fixtures.dart';
import 'canvas_harness.dart';
import 'fake_tool.dart';

void main() {
  late EditPreview preview;
  late EditCanvasController canvas;

  Future<void> show(
    WidgetTester tester, {
    CanvasTool? tool,
    EditRecipe? recipe,
    EdgeInsets padding = EdgeInsets.zero,
    OutputClip? clip,
    Widget Function(Widget canvas)? host,
  }) async {
    preview = await tester.preview(recipe: recipe);
    canvas = EditCanvasController(
      frame: preview.frame,
      tool: tool,
      policy: EditCanvasPolicy.$Mobile,
    );
    addTearDown(canvas.dispose);
    final widget = EditCanvas(
      controller: canvas,
      preview: preview,
      padding: padding,
      clip: clip,
    );
    await tester.show(host?.call(widget) ?? widget);
  }

  Future<void> pinch(WidgetTester tester, double scale) async {
    final first = await tester.startGesture(tester.at(150, 200), pointer: 11);
    final second = await tester.startGesture(tester.at(250, 200), pointer: 12);
    await first.moveTo(tester.at(200 - 50 * scale, 200));
    await second.moveTo(tester.at(200 + 50 * scale, 200));
    await first.up();
    await second.up();
    await tester.pump();
  }

  group('what is painted', () {
    testWidgets('the result, whole in what the bars leave', (tester) async {
      await show(tester, padding: const EdgeInsets.only(bottom: 100));
      // 400 x 300 on top, nothing under it.
      final shot = await tester.shot();
      expect(shot.letterAt(100, 75), 'R');
      expect(shot.letterAt(300, 75), 'G');
      expect(shot.letterAt(100, 225), 'B');
      expect(shot.letterAt(300, 225), 'Y');
      expect(shot.letterAt(200, 350), '-');
    });

    testWidgets('already in its first frame', (tester) async {
      final preview = await tester.preview();
      final canvas = EditCanvasController(frame: preview.frame);
      addTearDown(canvas.dispose);
      await tester.show(
        EditCanvas(controller: canvas, preview: preview),
        settles: false,
      );
      expect((await tester.shot()).letterAt(100, 100), 'R');
    });

    testWidgets('a crop, its mirror, and the cut of the output', (
      tester,
    ) async {
      await show(
        tester,
        recipe: RenderFixtures.recipe(
          geometry: GeometryPart(
            center: SourcePoint(40, 30),
            size: SourceSize(40, 40),
            mirrored: true,
          ),
        ),
        clip: const OutputClip.ellipse(),
      );
      final shot = await tester.shot();
      expect(shot.quarters, 'GR/YB');
      expect(shot.corners, '--/--');
    });

    testWidgets('a new recipe, without a build', (tester) async {
      await show(tester);
      preview.recipe = RenderFixtures.recipe(
        geometry: GeometryPart.full(
          RenderFixtures.size,
        ).copyWith(quarterTurns: 2),
      );
      await tester.pump();
      expect((await tester.shot()).letterAt(100, 100), 'Y');
    });

    testWidgets('where the tool puts it, uncropped', (tester) async {
      final tool = FakeTool(
        placement: Float64List.fromList([
          ...[1, 0, 0, 0],
          ...[0, 1, 0, 0],
          ...[0, 0, 1, 0],
          ...[100, 200, 0, 1],
        ]),
      );
      await show(tester, tool: tool);
      final shot = await tester.shot();
      expect(shot.letterAt(105, 205), 'R');
      expect(shot.letterAt(175, 255), 'Y');
      expect(shot.letterAt(90, 205), '-');

      canvas.tool = null;
      await tester.pump();
      expect((await tester.shot()).letterAt(5, 60), 'R');
    });
  });

  group('gestures', () {
    testWidgets('the tool gets the pointer in the canvas\'s coordinates', (
      tester,
    ) async {
      final tool = _LastPointer();
      await show(tester, tool: tool);
      final gesture = await tester.startGesture(
        tester.at(30, 40),
        kind: PointerDeviceKind.stylus,
      );
      expect(tool.last!.position, const Offset(30, 40));
      expect(tool.last!.kind, PointerDeviceKind.stylus);
      await gesture.moveTo(tester.at(50, 60));
      expect(tool.last!.position, const Offset(50, 60));
      await gesture.up();
      expect(tool.log.last, startsWith('up'));
    });

    testWidgets('a taken one is not a swipe of the host\'s page', (
      tester,
    ) async {
      final pages = PageController();
      addTearDown(pages.dispose);
      await show(
        tester,
        tool: FakeTool(),
        host: (canvas) =>
            PageView(controller: pages, children: [canvas, const SizedBox()]),
      );
      await tester.dragFrom(tester.at(300, 200), const Offset(-250, 0));
      await tester.pumpAndSettle();
      expect(pages.page, 0);

      canvas.tool = null;
      await tester.dragFrom(tester.at(300, 200), const Offset(-250, 0));
      await tester.pumpAndSettle();
      expect(pages.page, 1);
    });

    testWidgets('a tap on a whole picture without a tool is the host\'s', (
      tester,
    ) async {
      var taps = 0;
      await show(
        tester,
        host: (canvas) => GestureDetector(onTap: () => taps++, child: canvas),
      );
      await tester.tapAt(tester.at(200, 200));
      expect(taps, 1);
    });

    testWidgets('a pinch zooms inside a page and comes back by itself', (
      tester,
    ) async {
      final pages = PageController();
      addTearDown(pages.dispose);
      await show(
        tester,
        host: (canvas) =>
            PageView(controller: pages, children: [canvas, const SizedBox()]),
      );
      await pinch(tester, 2);
      expect(canvas.view.value!.zoom, moreOrLessEquals(2));
      expect(pages.page, 0);

      await pinch(tester, 3);
      expect(canvas.view.value!.zoom, greaterThan(3));
      await tester.pumpAndSettle();
      expect(canvas.view.value!.zoom, 3);
    });

    testWidgets('a mouse\'s wheel zooms the canvas, not the host\'s list', (
      tester,
    ) async {
      final list = ScrollController();
      addTearDown(list.dispose);
      await show(
        tester,
        host: (canvas) => ListView(
          controller: list,
          children: [
            SizedBox(height: 390, child: canvas),
            const SizedBox(height: 900),
          ],
        ),
      );
      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(mouse.hover(tester.at(200, 200)));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, -100)));
      await tester.pump();
      expect(canvas.view.value!.zoom, moreOrLessEquals(1.15));
      expect(list.offset, 0);
    });

    testWidgets('a trackpad zooms', (tester) async {
      await show(tester);
      final trackpad = await tester.createGesture(
        kind: PointerDeviceKind.trackpad,
      );
      await trackpad.panZoomStart(tester.at(200, 200));
      await trackpad.panZoomUpdate(tester.at(200, 200), scale: 2);
      await trackpad.panZoomEnd();
      await tester.pump();
      expect(canvas.view.value!.zoom, moreOrLessEquals(2));
    });

    testWidgets('a trackpad zooms in a browser, where its pinch comes as '
        'signals', (tester) async {
      final list = ScrollController();
      addTearDown(list.dispose);
      await show(
        tester,
        host: (canvas) => ListView(
          controller: list,
          children: [
            SizedBox(height: 390, child: canvas),
            const SizedBox(height: 900),
          ],
        ),
      );
      final position = tester.at(200, 200);
      for (var i = 0; i < 2; i++) {
        await tester.sendEventToBinding(
          PointerScaleEvent(position: position, scale: 1.5),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(canvas.view.value!.zoom, moreOrLessEquals(2.25));
      await tester.pumpAndSettle();
      expect(canvas.view.value!.zoom, moreOrLessEquals(2.25));
      expect(list.offset, 0);
    });

    testWidgets('the tool chooses the cursor', (tester) async {
      await show(tester, tool: FakeTool(cursor: SystemMouseCursors.precise));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.at(100, 100));
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.at(110, 100));
      await tester.pump();
      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.precise,
      );
    });
  });

  testWidgets('what can be held has a closed hand while a button is down, and '
      'so has the picture that is moved', (tester) async {
    await show(tester, tool: FakeTool(cursor: SystemMouseCursors.grab));
    MouseCursor? cursor() =>
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
    for (final buttons in [kPrimaryMouseButton, kMiddleMouseButton]) {
      final mouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: buttons,
      );
      await mouse.addPointer(location: tester.at(100, 100));
      await mouse.moveTo(tester.at(110, 100));
      await tester.pump();
      expect(cursor(), SystemMouseCursors.grab);
      await mouse.down(tester.at(110, 100));
      await tester.pump();
      expect(cursor(), SystemMouseCursors.grabbing);
      await mouse.up();
      await tester.pump();
      expect(cursor(), SystemMouseCursors.grab);
      await mouse.removePointer();
    }
  });

  testWidgets('the tool gets frames while it needs them', (tester) async {
    final tool = FakeTool();
    await show(tester, tool: tool);
    tool.log.clear();
    tool.needsFrames.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 30));
    expect(tool.log, ['0 ms', '20 ms', '30 ms']);
    tool.needsFrames.value = false;
    await tester.pump(const Duration(milliseconds: 30));
    expect(tool.log, hasLength(3));
  });

  testWidgets('moved to another place of the tree, it goes on', (tester) async {
    final tool = FakeTool();
    await show(tester, tool: tool);
    await tester.show(
      Row(
        children: [
          Expanded(
            child: EditCanvas(controller: canvas, preview: preview),
          ),
          const SizedBox(width: 100),
        ],
      ),
    );
    await tester.pump();
    expect(canvas.view.value!.size, const Size(300, 400));
    expect(tool.view, canvas.view.value);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tool.view, isNull);
  });
}

final class _LastPointer extends FakeTool {
  CanvasPointer? last;

  @override
  bool pointerDown(CanvasPointer pointer) {
    last = pointer;
    return super.pointerDown(pointer);
  }

  @override
  void pointerMove(CanvasPointer pointer) {
    last = pointer;
    super.pointerMove(pointer);
  }
}
