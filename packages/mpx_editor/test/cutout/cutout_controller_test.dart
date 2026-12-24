import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import 'cutout_driver.dart';

void main() {
  group('looking for subjects', () {
    test('runs once, on the still as it is worked on', () async {
      final driver = CutoutDriver();
      expect(driver.cutout.value.offer, const CutoutOffer$None());
      await driver.look();
      driver.cutout.look(driver.segmenter);
      await driver.pump();

      expect(driver.cutout.value.offer, const CutoutOffer$Ready(2));
      expect(driver.segmenter.stills.single.size, FakeCutoutPicture.still);
      expect(driver.picture.reads, 1);
    });

    test('no subject is no offer, not an error', () async {
      final driver = CutoutDriver();
      driver.segmenter.find = (_) => const [];
      await driver.look();
      expect(driver.cutout.value.offer, const CutoutOffer$None());
      expect(driver.cutout.startPick(), isFalse);
    });

    test('a run that fails is as no subject', () async {
      final driver = CutoutDriver();
      driver.segmenter.failure = const SegmentationFailed('memory');
      final recorder = RecordingDiagnostics.install();
      await driver.look();
      expect(
        recorder.events.last,
        isMpxEvent(
          op: EditOp.subjectsNotSought,
          error: driver.segmenter.failure,
        ),
      );
      expect(driver.cutout.value.offer, const CutoutOffer$None());
    });

    test('a picture with transparency is cut out already', () async {
      final driver = CutoutDriver();
      driver.picture.alpha = 0;
      await driver.look();
      expect(driver.segmenter.stills, isEmpty);
      expect(driver.cutout.value.offer, const CutoutOffer$None());
    });

    test('while the model comes it is asked again, and runs once it is '
        'there', () async {
      final driver = CutoutDriver(
        policy: const CutoutPolicy(retry: Duration(milliseconds: 4)),
      );
      driver.segmenter.availability.value =
          const SegmentationAvailability.preparing();
      await driver.look();
      expect(driver.cutout.value.offer, const CutoutOffer$Preparing());
      driver.segmenter.availability.value =
          const SegmentationAvailability.preparing(progress: 0.5);
      expect(driver.cutout.value.offer, const CutoutOffer$Preparing(0.5));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(driver.segmenter.prepares, greaterThan(2));

      driver.segmenter.availability.value =
          const SegmentationAvailability.available();
      await driver.pump();
      expect(driver.cutout.value.offer, const CutoutOffer$Ready(2));
      final asked = driver.segmenter.prepares;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(driver.segmenter.prepares, asked);
    });

    test('a model that goes away is waited for again', () async {
      final driver = CutoutDriver();
      driver.segmenter
        ..failure = const SegmentationFailed(SegmentationFailed.unavailable)
        ..hold = true;
      await driver.look();
      driver.segmenter
        ..availability.value = const SegmentationAvailability.preparing()
        ..answerHeld();
      await driver.pump();
      expect(driver.cutout.value.offer, const CutoutOffer$Preparing());

      driver.segmenter
        ..failure = null
        ..hold = false
        ..availability.value = const SegmentationAvailability.available();
      await driver.pump();
      expect(driver.cutout.value.offer, const CutoutOffer$Ready(2));
    });

    test('where there is none, nothing is offered', () async {
      final driver = CutoutDriver();
      driver.segmenter.availability.value =
          const SegmentationAvailability.unavailable();
      await driver.look();
      expect(driver.cutout.value.offer, const CutoutOffer$None());
    });

    test('an answer after the end is dropped', () async {
      final segmenter = FakeSubjectSegmenter()..hold = true;
      final cutout = CutoutController(
        source: const MediaDimensions(400, 300),
        picture: FakeCutoutPicture(),
      )..look(segmenter);
      await Future<void>.delayed(Duration.zero);
      cutout.dispose();
      segmenter.answerHeld();
      await Future<void>.delayed(Duration.zero);
    });
  });

  group('the pick', () {
    test('a burst of taps cuts out one subject once', () async {
      final driver = CutoutDriver();
      await driver.look();
      driver.cutout.startPick();
      for (var i = 0; i < 5; i++) {
        driver.tap(80, 80);
      }
      driver.cutout.advance(const Duration(seconds: 1));
      await driver.pump();
      driver.tap(300, 180);
      await driver.pump();

      expect(driver.steps, 1);
      expect(driver.picture.masks, hasLength(1));
    });

    test('a finger that went on is no tap', () async {
      final driver = CutoutDriver();
      await driver.look();
      driver.cutout.startPick();
      driver
        ..down(80, 80)
        ..move(140, 80)
        ..up(140, 80);
      expect(driver.cutout.value.phase, const CutoutPhase$Picking());
    });

    test(
      'beside every subject: all of them where the policy says so',
      () async {
        final driver = CutoutDriver(policy: CutoutPolicy.$IOS);
        await driver.look();
        driver.cutout.startPick();
        driver.tap(200, 20);
        driver.cutout.advance(const Duration(seconds: 1));
        await driver.pump();
        expect(driver.picture.masks.single, CutoutDriver.subjects);
      },
    );

    test('the same subject again is the same file', () async {
      final driver = CutoutDriver();
      await driver.look();
      await driver.cut();
      final mask = driver.cutout.value.part!.baseMask;
      driver.cutout.removeCut();
      await driver.cut();
      expect(driver.cutout.value.part!.baseMask, mask);
      expect(driver.picture.masks, hasLength(1));
    });

    test(
      'the cut waits for the rest to go, and the rest stays covered',
      () async {
        final driver = CutoutDriver();
        await driver.look();
        driver.cutout.startPick();
        expect(driver.cutout.scene.value!.subjects, hasLength(2));
        expect(driver.cutout.needsFrames.value, isTrue);
        driver.tap(80, 80);
        driver.cutout.advance(const Duration(milliseconds: 100));
        await driver.pump();
        final scene = driver.cutout.scene.value!;
        expect(scene.dissolve, allOf(greaterThan(0), lessThan(1)));
        expect(scene.picked!.contains(const Offset(80, 80)), isTrue);
        expect(scene.picked!.contains(const Offset(300, 180)), isFalse);
        expect(driver.steps, 0);

        driver.cutout.advance(const Duration(seconds: 1));
        expect(driver.cutout.scene.value!.dissolve, 1);
        await driver.pump();
        expect(driver.steps, 1);
        expect(driver.cutout.scene.value, isNull);
        expect(driver.cutout.needsFrames.value, isFalse);
      },
    );

    test('no motion, or no canvas to see it on: at once', () async {
      final driver = CutoutDriver();
      await driver.look();
      driver.cutout
        ..reducesMotion = true
        ..startPick();
      driver.tap(80, 80);
      await driver.pump();
      expect(driver.steps, 1);

      driver.cutout
        ..removeCut()
        ..reducesMotion = false
        ..startPick();
      driver.tap(80, 80);
      driver.cutout.viewChanged(null);
      await driver.pump();
      expect(driver.steps, 3);
    });

    test('a mask that cannot be made is told, and picked again', () async {
      final driver = CutoutDriver();
      await driver.look();
      driver.picture.failure = StateError('no room');
      driver.cutout.startPick();
      driver.tap(80, 80);
      driver.cutout.advance(const Duration(seconds: 1));
      await driver.pump();

      expect(driver.events, [
        const CutoutEvent$Picked(),
        CutoutEvent$Failed(driver.picture.failure!),
      ]);
      expect(driver.cutout.value.phase, const CutoutPhase$Picking());
    });

    test('an outline that is on stays over a new cut', () async {
      final driver = CutoutDriver();
      await driver.look();
      driver.cutout.toggleOutline();
      await driver.cut();
      expect(driver.cutout.value.part!.outline, 0.5);
    });
  });

  group('the brush', () {
    test('a tap is a dot, a drag a stroke; each one step', () {
      final driver = CutoutDriver();
      driver.cutout.setBrush(MaskMode.erase);
      driver
        ..tap(10, 10)
        ..stroke();
      final strokes = driver.cutout.value.part!.strokes;
      expect(strokes.first.path.points, hasLength(1));
      expect(strokes.last.path.points.length, greaterThan(1));
      expect(driver.steps, 2);
    });

    test('its size divides by the zoom', () {
      final driver = CutoutDriver();
      driver.cutout
        ..setBrush(MaskMode.erase)
        ..setSize(1);
      driver.tap(100, 100);
      expect(driver.cutout.brushWidth, closeTo(32, 1e-6));
      driver.show(zoom: 4);
      expect(driver.cutout.brushWidth, closeTo(32, 1e-6));
      driver.tap(100, 100);

      final [whole, zoomed] = driver.cutout.value.part!.strokes;
      expect(whole.size, closeTo(32, 0.1));
      expect(zoomed.size, closeTo(8, 0.1));
      expect(zoomed.path.points.single.x, closeTo(25, 0.1));
    });

    test('a stroke in progress is in the value, not yet a step', () {
      final driver = CutoutDriver();
      driver.cutout.setBrush(MaskMode.erase);
      driver
        ..down(10, 10)
        ..move(60, 60);
      expect(driver.cutout.value.part!.strokes, hasLength(1));
      expect(driver.cutout.value.isReady, isFalse);
      expect(driver.steps, 0);
    });

    test('there is nothing to restore in a whole picture', () {
      final driver = CutoutDriver();
      driver.cutout.setBrush(MaskMode.restore);
      expect(driver.down(10, 10), isTrue);
      driver.up(10, 10);
      expect(driver.cutout.value.part, isNull);
      expect(driver.steps, 0);
    });

    test('past the most strokes one is refused and told', () {
      final driver = CutoutDriver(policy: const CutoutPolicy(maxStrokes: 2));
      driver.cutout.setBrush(MaskMode.erase);
      driver
        ..stroke()
        ..stroke()
        ..stroke();
      expect(driver.cutout.value.part!.strokes, hasLength(2));
      expect(driver.events.last, const CutoutEvent$Full());
    });

    test('a stroke stays when the picture moves under it', () {
      final driver = CutoutDriver();
      driver.cutout.setBrush(MaskMode.erase);
      driver
        ..down(100, 100)
        ..move(150, 100);
      final drawn = driver.cutout.value.part;
      driver.show(zoom: 2);
      expect(driver.cutout.value.part, drawn);
      expect(driver.steps, 1);
      driver
        ..move(10, 10)
        ..up(10, 10);
      expect(driver.cutout.value.part, drawn);
      expect(driver.steps, 1);
    });

    test('is shown under a mouse as large as it is, not under a finger', () {
      final CutoutDriver(:cutout) = CutoutDriver()..show(zoom: 2);
      void hover(Offset? at, {bool isMouse = true}) => cutout.hover(
        at == null
            ? null
            : CanvasPointer(
                1,
                at,
                kind: isMouse
                    ? PointerDeviceKind.mouse
                    : PointerDeviceKind.touch,
              ),
      );
      hover(const Offset(50, 60));
      expect(cutout.brushMark.value, isNull);
      cutout
        ..setBrush(MaskMode.erase)
        ..setSize(1);
      final mark = cutout.brushMark.value!;
      expect(mark.center, const Offset(50, 60));
      expect(mark.width, closeTo(32, 1e-6));
      hover(const Offset(50, 60), isMouse: false);
      expect(cutout.brushMark.value, isNull);
      hover(const Offset(50, 60));
      hover(null);
      expect(cutout.brushMark.value, isNull);
    });

    test('the cursor', () async {
      final driver = CutoutDriver();
      const mouse = CanvasPointer(1, Offset(10, 10));
      expect(driver.cutout.hover(mouse), MouseCursor.defer);
      driver.cutout.setBrush(MaskMode.erase);
      expect(driver.cutout.hover(mouse), SystemMouseCursors.precise);
      await driver.look();
      driver.cutout.startPick();
      expect(driver.cutout.hover(mouse), SystemMouseCursors.click);
    });
  });

  group('the outline', () {
    test('shows while it is dragged, and is one step at the end', () {
      final driver = CutoutDriver();
      driver.cutout
        ..setOutline(0.2, isDone: false)
        ..setOutline(0.7, isDone: false);
      expect(driver.cutout.value.part!.outline, 0.7);
      expect(driver.steps, 0);
      driver.cutout.setOutline(0.7);
      expect(driver.steps, 1);
      driver.cutout.setOutline(0.7);
      expect(driver.steps, 1);
    });

    test('held, the cutout is not ready; any other command ends that as a '
        'step', () {
      final driver = CutoutDriver();
      driver.cutout.setOutline(0.2, isDone: false);
      expect(driver.cutout.value.phase, const CutoutPhase$Outlining());
      expect(driver.cutout.value.isReady, isFalse);
      driver.cutout.setBrush(MaskMode.erase);
      expect(driver.cutout.value.isReady, isTrue);
      expect(driver.steps, 1);

      driver.cutout
        ..setOutline(0.9, isDone: false)
        ..restore(null);
      expect(driver.cutout.value.isReady, isTrue);
      expect(driver.cutout.value.part, isNull);
      expect(driver.steps, 1);
    });

    test('off with nothing cut is no cutout at all', () {
      final driver = CutoutDriver();
      driver.cutout
        ..toggleOutline()
        ..toggleOutline();
      expect(driver.cutout.value.part, isNull);
      expect(driver.steps, 2);
    });
  });

  test('every platform has its preset', () {
    CutoutPolicy of(EditPlatform platform) => CutoutPolicy.forEnvironment(
      EditEnvironment(
        platform: platform,
        width: EditWidthClass.narrow,
        input: EditInputClass.touch,
      ),
    );
    expect(of(EditPlatform.android), CutoutPolicy.$Android);
    expect(of(EditPlatform.iOS), CutoutPolicy.$IOS);
    expect(of(EditPlatform.macOS), CutoutPolicy.$Desktop);
    expect(of(EditPlatform.desktop), CutoutPolicy.$Desktop);
    expect(of(EditPlatform.web), CutoutPolicy.$Web);
  });
}
