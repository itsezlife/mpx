import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../render/render_fixtures.dart';
import 'skin_finders.dart';

extension on WidgetTester {
  /// Lets decoding and rendering end, which run outside of the test's time.
  Future<void> work() async {
    for (var i = 0; i < 6; i++) {
      await runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await pump(const Duration(milliseconds: 100));
    }
  }

  /// Opens the sticker editor over the quarters, in the cutout.
  Future<(EditSurfaceController, List<EditResult?>)> openCutout({
    FakeSubjectSegmenter? segmenter,
    bool disableAnimations = false,
    EditorLabels labels = const EditorLabels(),
    double textScale = 1,
    TargetPlatform platform = TargetPlatform.android,
  }) async {
    final image = RenderFixtures.quarters();
    addTearDown(image.dispose);
    final results = <EditResult?>[];
    late BuildContext page;
    await pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: platform),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: disableAnimations,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            page = context;
            return const SizedBox();
          },
        ),
      ),
    );
    unawaited(
      MediaEditor.open(
        page,
        item: EditItem.photo(EditSource.image(image)),
        scenario: EditScenario.sticker,
        files: FakeEditFiles(),
        encoder: FakePixelEncoder(),
        slots: EditSlots(segmenter: segmenter),
        look: platform == TargetPlatform.android
            ? EditorLook(labels: labels)
            : null,
        // A computer leaves it to the host.
        policy: (preset) =>
            preset.copyWith(turnedOn: {...preset.turnedOn, EditTool.cutout}),
      ).then(results.add),
    );
    await work();
    await tap(findPress(labels.cutout));
    // Not until it settles: contours go on moving.
    await pump();
    await pump(const Duration(seconds: 1));
    await pump(const Duration(seconds: 1));
    await pump();
    return (widget<EditSurface>(find.byType(EditSurface)).controller, results);
  }
}

/// A subject over the red quarter of 80 x 60.
FakeSubjectSegmenter _segmenter() => FakeSubjectSegmenter(
  find: (_) => [FakeSubjectSegmenter.rectangle(0, 0, 40, 30)],
);

void main() {
  testWidgets("on a desktop its sign is in the crop's bar, and its choices in "
      'a second bar over that', (tester) async {
    for (final width in [420.0, 1200.0]) {
      tester.view
        ..physicalSize = Size(width, 700)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final (surface, _) = await tester.openCutout(
        segmenter: _segmenter(),
        platform: TargetPlatform.macOS,
      );
      expect(surface.value.mode, EditMode.cutout);
      expect(tester.takeException(), isNull);
      final plates = [
        for (final plate in find.byType(EditorWindowPlate).evaluate())
          if (tester.getRect(find.byWidget(plate.widget)) case final rect
              when rect.top < 700)
            rect,
      ]..sort((a, b) => a.top.compareTo(b.top));
      expect(plates, hasLength(2));
      expect(plates.first.bottom, plates.last.top - 6);
      await tester.tap(findPress('Erase').hitTestable());
      await tester.pump();
      expect(surface.session.cutout.value.brush, MaskMode.erase);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('in a wide window its choices are cells in the column', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1000, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (surface, _) = await tester.openCutout(segmenter: _segmenter());
    final cutout = surface.session.cutout;
    expect(find.byType(EditorColumn), findsOneWidget);
    expect(findPress('Undo'), findsOneWidget);
    await tester.tap(findPress('Erase'));
    await tester.pump();
    expect(cutout.value.brush, MaskMode.erase);
    // A size has no sign.
    expect(find.text('50'), findsOneWidget);
    final box = tester.getRect(find.byType(EditorSlider));
    final mouse = await tester.startGesture(
      Offset(box.left + 120, box.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(60, 0));
    await tester.pump();
    final size = cutout.value.size;
    tester.view.physicalSize = const Size(600, 700);
    await tester.pump();
    await tester.pump();
    await mouse.up();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(EditorColumn), findsNothing);
    expect(cutout.value.size, size);
    expect(cutout.value.isSizing, isFalse);
  });

  /// Where the point ([x], [y]) of the picture is on the screen.
  Offset at(EditSurfaceController surface, double x, double y) =>
      surface.canvas!.view.value!.toCanvas(Offset(x, y));

  testWidgets('cut out, erase, outline, undo, finish', (tester) async {
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final (surface, results) = await tester.openCutout(segmenter: _segmenter());
    final cutout = surface.session.cutout;
    EditorTextCheck.expectRooted(tester);
    expect(findPress('Undo cut'), findsNothing);

    // A burst on the button starts one picking, and does not end it.
    await tester.tap(findPress('Cut out').hitTestable());
    await tester.tap(find.text('Cut out'), warnIfMissed: false);
    await tester.pump();
    expect(cutout.value.phase, const CutoutPhase$Picking());
    expect(find.text('Tap an object to cut it out'), findsOneWidget);
    EditorTextCheck.expectRooted(tester);

    final erase = tester.getCenter(findPress('Erase'));
    await tester.tapAt(at(surface, 20, 15));
    await tester.tapAt(at(surface, 20, 15));
    await tester.pump();
    expect(cutout.value.phase, const CutoutPhase$Cutting());
    expect(tester.getCenter(findPress('Erase')), erase);
    await tester.work();
    expect(cutout.value.isCut, isTrue);
    expect(haptics, ['HapticFeedbackType.mediumImpact']);
    await tester.pumpAndSettle();
    expect(findPress('Cut out'), findsNothing);
    expect(findPress('Undo cut'), findsOneWidget);

    await tester.tap(findPress('Erase'));
    await tester.pump();
    expect(find.text('Size'), findsOneWidget);
    await tester.dragFrom(at(surface, 10, 10), const Offset(40, 0));
    await tester.pump();
    expect(cutout.value.part!.strokes, hasLength(1));

    await tester.tap(findPress('Outline'));
    await tester.pumpAndSettle();
    expect(cutout.value.brush, isNull);
    expect(cutout.value.part!.outline, 0.5);

    final slider = tester.getRect(find.byType(EditorSlider));
    await tester.dragFrom(
      Offset(slider.center.dx, slider.center.dy),
      const Offset(600, 0),
    );
    await tester.pumpAndSettle();
    expect(cutout.value.part!.outline, 1);
    await tester.tap(findPress('Undo'));
    await tester.pumpAndSettle();
    expect(cutout.value.part!.outline, 0.5);

    await tester.tap(findPress('Done').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(findPress('Done').hitTestable());
    await tester.work();
    final result = results.single!;
    expect(result.recipe.cutout!.strokes, hasLength(1));
    expect(result.files, contains(result.recipe.cutout!.baseMask));
  });

  testWidgets('without a segmenter the mask is worked by hand', (tester) async {
    final (surface, _) = await tester.openCutout();
    expect(findPress('Cut out'), findsNothing);
    await tester.tap(findPress('Erase'));
    await tester.pump();
    await tester.tapAt(at(surface, 60, 40));
    await tester.pump();
    expect(surface.session.recipe.value!.cutout!.strokes, hasLength(1));
    // The brush goes away with a second tap on its button.
    await tester.tap(findPress('Erase'));
    await tester.pump();
    expect(surface.session.cutout.value.brush, isNull);
  });

  testWidgets('the size shows on the picture while it is chosen', (
    tester,
  ) async {
    final (surface, _) = await tester.openCutout();
    final cutout = surface.session.cutout;
    await tester.tap(findPress('Erase'));
    await tester.pump();
    final place = tester.getRect(find.byType(EditorSlider));
    final finger = await tester.startGesture(
      place.center,
      kind: PointerDeviceKind.mouse,
    );
    await finger.moveBy(const Offset(40, 0));
    await finger.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(cutout.value.isSizing, isTrue);
    expect(cutout.value.size, greaterThan(0.5));
    await finger.cancel();
    await tester.pump();
    expect(cutout.value.isSizing, isFalse);
    expect(cutout.value.size, 0.5, reason: 'taken away, it goes back');
  });

  testWidgets('nothing moves where the user asked for that', (tester) async {
    final (surface, _) = await tester.openCutout(
      segmenter: _segmenter(),
      disableAnimations: true,
    );
    await tester.tap(findPress('Cut out').hitTestable());
    await tester.pump();
    await tester.tapAt(at(surface, 20, 15));
    await tester.work();
    expect(surface.session.cutout.value.isCut, isTrue);
  });

  testWidgets('long words and a large text fit', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (surface, _) = await tester.openCutout(
      segmenter: _segmenter(),
      textScale: 2,
      labels: const EditorLabels(
        erase: 'Hintergrund entfernen',
        cutoutHint: 'Tippe auf einen Gegenstand im Bild, um ihn auszuschneiden',
      ),
    );
    expect(tester.takeException(), isNull);
    surface.session.cutout.startPick();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
