import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../render_fixtures.dart';
import 'canvas_harness.dart';

void main() {
  CropController crop({
    CropFrame frame = const CropFrame.free(),
    CropPolicy policy = CropPolicy.$Android,
    CropMotion motion = CropMotion.$Android,
  }) {
    final crop = CropController(
      source: RenderFixtures.size,
      frame: frame,
      policy: policy,
      motion: motion,
    );
    addTearDown(crop.dispose);
    return crop;
  }

  // The dim of the defaults over the four colours, to a rounding.
  bool isDimmed(List<int> pixel) =>
      pixel.take(3).every((value) => value < 3 || (value - 128).abs() < 3) &&
      pixel.take(3).any((value) => value > 3);

  group('one tool alone', () {
    testWidgets('a crop to a file, with no session', (tester) async {
      final preview = await tester.preview();
      final avatar = crop(
        frame: const CropFrame.locked(ratio: 1, shape: CropShape.ellipse()),
      );
      await tester.show(CropView(controller: avatar, preview: preview));

      avatar.turn();
      await tester.pumpAndSettle();
      // A drag to the right edge of the picture, by hand.
      await tester.dragFrom(tester.at(200, 200), const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(avatar.value.isReady, isTrue);

      final encoder = FakePixelEncoder();
      final source = RenderFixtures.quarters();
      addTearDown(source.dispose);
      final still = (await tester.runAsync(
        () => EditRender.still(
          source: EditSource.image(source),
          recipe: RenderFixtures.recipe(geometry: avatar.value.geometry),
          output: const OutputSpec(maxSide: 40),
          encoder: encoder,
          outputPath: 'avatar.jpg',
        ),
      ))!;
      expect(still.size, const MediaDimensions(40, 40));

      // What the frame shows is what the file has.
      final shown = await tester.shot();
      final frame = avatar.scene.value!.frame;
      final pixels = FakePixelEncoder.decode(encoder.files[still.path]!);
      for (final (x, y) in [(0.3, 0.3), (0.7, 0.3), (0.3, 0.7), (0.7, 0.7)]) {
        expect(
          shown.letterAt(
            (frame.left + frame.width * x).round(),
            (frame.top + frame.height * y).round(),
          ),
          pixels.letterAt((40 * x).round(), (40 * y).round()),
        );
      }
    });
  });

  group('the frame', () {
    testWidgets('a rectangle is outlined, with marks at its corners', (
      tester,
    ) async {
      await tester.show(
        CropView(
          controller: crop(),
          preview: await tester.preview(),
          padding: const EdgeInsets.all(20),
          tokens: const CropFrameTokens(
            outline: Color(0xFFFFFFFF),
            handle: Color(0xFFFF00FF),
          ),
        ),
      );
      // 360 x 270 at (20, 65).
      final shot = await tester.shot();
      expect(shot.letterAt(200, 65), 'W');
      expect(shot.letterAt(20, 200), 'W');
      expect(shot.at(19, 64), [255, 0, 255, 255]);
      expect(shot.at(30, 64), [255, 0, 255, 255]);
      expect(shot.at(381, 335), [255, 0, 255, 255]);
      expect(shot.letterAt(100, 130), 'R');
    });

    for (final (name, shape, inside) in [
      ('a circle', const CropShape.ellipse(), 60.0),
      ('a rounded square', const CropShape.roundedRect(0.25), 32.0),
    ]) {
      testWidgets('$name is a hint: the dim shows it, the output is whole', (
        tester,
      ) async {
        final hint = crop(frame: CropFrame.locked(ratio: 1, shape: shape));
        await tester.show(
          CropView(
            controller: hint,
            preview: await tester.preview(),
            padding: EdgeInsets.zero,
          ),
        );
        // The frame is all of the 400 x 400.
        final shot = await tester.shot();
        expect(isDimmed(shot.at(5, 5)), isTrue);
        expect(isDimmed(shot.at(395, 395)), isTrue);
        expect(shot.letterAt(inside.round(), inside.round()), 'R');

        final recipe = RenderFixtures.recipe(geometry: hint.value.geometry);
        final whole = (await tester.runAsync(
          () => RenderFixtures.still(recipe),
        ))!;
        expect(whole.corners, 'RG/BY');
      });
    }

    for (final (name, shape, clip) in [
      ('a circle', const CropShape.ellipse(), const OutputClip.ellipse()),
      (
        'a rounded square',
        const CropShape.roundedRect(0.25),
        const OutputClip.roundedRect(0.25),
      ),
    ]) {
      testWidgets('$name is a mask when the output says so', (tester) async {
        final mask = crop(frame: CropFrame.locked(ratio: 1, shape: shape));
        await tester.show(
          CropView(controller: mask, preview: await tester.preview()),
        );
        final recipe = RenderFixtures.recipe(geometry: mask.value.geometry);
        final cut = (await tester.runAsync(
          () => RenderFixtures.still(
            recipe,
            output: OutputSpec(
              format: StillFormat.png,
              alpha: true,
              clip: clip,
            ),
          ),
        ))!;
        expect(cut.corners, '--/--');
        expect(cut.quarters, 'RG/BY');
      });
    }

    testWidgets('the grid shows while the picture is dragged', (tester) async {
      final view = crop();
      await tester.show(
        CropView(
          controller: view,
          preview: await tester.preview(),
          padding: EdgeInsets.zero,
          tokens: const CropFrameTokens(grid: Color(0xFFFFFFFF)),
        ),
      );
      // The frame is 400 x 300 at (0, 50): a line at a third of it.
      expect((await tester.shot()).letterAt(100, 150), 'R');
      final gesture = await tester.startGesture(tester.at(200, 200));
      await gesture.moveBy(const Offset(2, 0));
      await tester.pumpAndSettle();
      // Between two pixels, so half of the line is in each.
      expect((await tester.shot()).at(100, 149)[1], greaterThan(120));
      await gesture.up();
      await tester.pumpAndSettle();
      expect((await tester.shot()).letterAt(100, 149), 'R');
    });
  });

  group('input by the policy', () {
    testWidgets('a handle resizes the frame, then it fills again', (
      tester,
    ) async {
      final view = crop();
      await tester.show(
        CropView(controller: view, preview: await tester.preview()),
      );
      final rest = view.scene.value!.frame;
      final gesture = await tester.startGesture(
        tester.at(rest.right, rest.bottom),
      );
      await gesture.moveBy(const Offset(-184, -138));
      await tester.pump();
      expect(
        view.value.phase,
        const CropPhase$Resizing(CropHandle.bottomRight),
      );
      expect(view.scene.value!.frame.size, rest.size / 2);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(view.scene.value!.frame.size, rest.size);
      expect(view.value.geometry!.size, SourceSize(40, 30));
    });

    testWidgets('a pinch zooms the crop, not the canvas', (tester) async {
      final view = crop();
      await tester.show(
        CropView(controller: view, preview: await tester.preview()),
      );
      final first = await tester.startGesture(tester.at(150, 200), pointer: 1);
      final second = await tester.startGesture(tester.at(250, 200), pointer: 2);
      await first.moveTo(tester.at(100, 200));
      await second.moveTo(tester.at(300, 200));
      await first.up();
      await second.up();
      await tester.pumpAndSettle();
      expect(view.value.geometry!.size, SourceSize(40, 30));
      expect(view.scene.value!.frame.width, 368);
    });

    testWidgets('a mouse: the wheel zooms where the policy says so', (
      tester,
    ) async {
      for (final (policy, zooms) in [
        (CropPolicy.$Web, true),
        (CropPolicy.$Desktop, false),
      ]) {
        final view = crop(policy: policy);
        await tester.show(
          CropView(controller: view, preview: await tester.preview()),
        );
        final mouse = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(mouse.hover(tester.at(200, 200)));
        await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
        await tester.pumpAndSettle();
        expect(view.value.geometry != null, zooms);
        await tester.sendEventToBinding(mouse.removePointer());
      }
    });

    testWidgets('a mouse moves the frame over the picture on a desktop', (
      tester,
    ) async {
      final view = crop(policy: CropPolicy.$Desktop)
        ..restore(
          GeometryPart(center: SourcePoint(40, 30), size: SourceSize(40, 30)),
        );
      await tester.show(
        CropView(controller: view, preview: await tester.preview()),
      );
      final before = view.scene.value!;
      await tester.dragFrom(
        tester.at(200, 200),
        const Offset(46, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      final after = view.scene.value!;
      expect(
        after.frame,
        rectMoreOrLessEquals(
          before.frame.shift(const Offset(46, 0)),
          epsilon: 0.1,
        ),
      );
      expect(
        after.toCanvas(SourcePoint(40, 30)),
        offsetMoreOrLessEquals(before.toCanvas(SourcePoint(40, 30))),
      );
    });

    testWidgets('a burst of taps on a button over the view is one turn', (
      tester,
    ) async {
      final view = crop();
      await tester.show(
        CropView(controller: view, preview: await tester.preview()),
      );
      for (var i = 0; i < 5; i++) {
        view.turn();
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();
      expect(view.value.geometry!.quarterTurns, 3);
    });
  });

  testWidgets('with less motion a turn is there at once, and the crop keeps '
      'its own motion', (tester) async {
    final view = crop();
    await tester.show(
      CropView(controller: view, preview: await tester.preview()),
      disableAnimations: true,
    );
    view.turn();
    expect(view.value.isReady, isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(view.motion, CropMotion.$Android);
  });

  testWidgets('a view that goes ends the gesture and leaves the crop usable', (
    tester,
  ) async {
    final view = crop();
    await tester.show(
      CropView(controller: view, preview: await tester.preview()),
    );
    final gesture = await tester.startGesture(tester.at(200, 200));
    await gesture.moveBy(const Offset(30, 0));
    await tester.pumpWidget(const SizedBox());
    await gesture.up();
    expect(view.scene.value, isNull);
    expect(view.value.isReady, isTrue);
  });

  testWidgets('a crop released with its view is not told again', (
    tester,
  ) async {
    final view = CropController(source: RenderFixtures.size);
    await tester.show(
      CropView(controller: view, preview: await tester.preview()),
    );
    await tester.pumpWidget(const SizedBox());
    view.dispose();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a layout may move the view: the crop stays on it', (
    tester,
  ) async {
    final view = crop();
    final preview = await tester.preview();
    await tester.show(CropView(controller: view, preview: preview));
    await tester.show(
      Column(
        children: [
          Expanded(
            child: CropView(controller: view, preview: preview),
          ),
          const SizedBox(height: 100),
        ],
      ),
    );
    await tester.pump();
    expect(
      view.scene.value!.frame.center,
      offsetMoreOrLessEquals(const Offset(200, 150)),
    );
    view.turn();
    await tester.pumpAndSettle();
    expect(view.scene.value!.frame.height, moreOrLessEquals(268));
  });

  testWidgets('another crop takes the place of the first', (tester) async {
    final first = crop();
    final second = crop();
    final preview = await tester.preview();
    await tester.show(CropView(controller: first, preview: preview));
    await tester.show(CropView(controller: second, preview: preview));
    await tester.pump();
    expect(first.scene.value, isNull);
    expect(second.scene.value, isNotNull);
  });
}
