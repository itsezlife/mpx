import 'dart:async';
import 'dart:convert';

import 'package:flutter/animation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../session/session_driver.dart';
import 'surface_driver.dart';

const _half = Duration(milliseconds: 100);
const _leg = Duration(milliseconds: 200);
const _locked = EditBrief(
  tools: SessionDriver.photoTools,
  frame: CropFrame.locked(ratio: 1),
);

void main() {
  group('the way between tools', () {
    String at(EditSurfaceController surface) =>
        '${surface.bars.value.toStringAsFixed(1)} '
        '${surface.panel.value.toStringAsFixed(1)} '
        '${surface.value.tool?.name ?? '-'}';

    test('in: the bars go, then the tool comes', () async {
      final SurfaceDriver(:surface) = await SurfaceDriver.open();
      expect(at(surface), '1.0 0.0 -');

      surface.enter(EditTool.brush);
      expect(surface.needsFrames.value, isTrue);
      expect(surface.canvas!.tool, isNull);
      surface.advance(_half);
      expect(at(surface), '0.5 0.0 -');
      surface.advance(_half);
      expect(at(surface), '0.0 0.0 brush');
      expect(surface.canvas!.tool, surface.session.paint);
      surface.advance(_half);
      expect(at(surface), '0.0 0.5 brush');
      surface.advance(_half);
      expect(at(surface), '0.0 1.0 brush');
      expect(surface.value.isResting, isTrue);
      expect(surface.needsFrames.value, isFalse);
    });

    test('out: the tool goes and leaves the picture, then the bars', () async {
      final driver = await SurfaceDriver.open()
        ..goInto(EditTool.brush);
      final surface = driver.surface
        ..accept()
        ..advance(_half);
      expect(at(surface), '0.0 0.5 brush');
      expect(surface.canvas!.tool, surface.session.paint);
      surface.advance(_half);
      expect(at(surface), '0.0 0.0 -');
      expect(surface.canvas!.tool, isNull);
      surface.advance(_leg);
      expect(at(surface), '1.0 0.0 -');
      expect(surface.value.isResting, isTrue);
    });

    test('from one tool to another the bars stay away', () async {
      final driver = await SurfaceDriver.open()
        ..goInto(EditTool.brush);
      final surface = driver.surface
        ..enter(EditTool.frame)
        ..advance(_leg);
      expect(at(surface), '0.0 0.0 frame');
      expect(surface.canvas!.tool, surface.session.crop);
      surface.advance(_leg);
      expect(at(surface), '0.0 1.0 frame');
    });

    test('each way has its own lengths, for each part', () async {
      const ms = Duration(milliseconds: 1);
      final SurfaceDriver(:surface) = await SurfaceDriver.open();
      String now() => '${at(surface)} ${surface.picture.value}';
      surface
        ..timing = EditSwitchTiming(
          leaving: EditSwitchLeg(
            bars: ms * 100,
            controls: ms * 50,
            picture: Duration.zero,
            curve: Curves.linear,
          ),
          arriving: EditSwitchLeg(
            bars: ms * 40,
            controls: ms * 200,
            picture: Duration.zero,
            curve: Curves.linear,
          ),
        )
        ..enter(EditTool.brush)
        ..advance(ms * 50);
      expect(now(), '0.5 0.0 - 0.0');
      surface.advance(ms * 50);
      // The picture takes no time: it is in the frame of the tool at once.
      expect(now(), '0.0 0.0 brush 1.0');
      surface.advance(ms * 100);
      expect(now(), '0.0 0.5 brush 1.0');
      surface.advance(ms * 100);
      expect(surface.value.isResting, isTrue);
      surface.accept();
      expect(now(), '0.0 1.0 brush 0.0');
      surface.advance(ms * 50);
      expect(now(), '0.0 0.0 - 0.0');
      surface.advance(ms * 40);
      expect(now(), '1.0 0.0 - 0.0');
      expect(surface.value.isResting, isTrue);
    });

    test('without motion it is there at once', () async {
      final SurfaceDriver(:surface) = await SurfaceDriver.open();
      surface
        ..timing = EditSwitchTiming.none
        ..enter(EditTool.brush);
      expect(at(surface), '0.0 1.0 brush');
      expect(surface.value.isResting, isTrue);
      expect(surface.needsFrames.value, isFalse);
      surface.accept();
      expect(at(surface), '1.0 0.0 -');
    });

    test('a colour tool opens its tab, and gets the fingers', () async {
      final driver = await SurfaceDriver.open(
        brief: const EditBrief(
          tools: {EditTool.adjust, EditTool.blur, EditTool.curves},
        ),
      );
      final SurfaceDriver(:surface) = driver;
      final adjust = surface.session.adjust;
      for (final (tool, section) in [
        (EditTool.adjust, AdjustSection.tools),
        (EditTool.blur, AdjustSection.blur),
        (EditTool.curves, AdjustSection.curves),
      ]) {
        expect(surface.enter(tool), isTrue);
        driver.settle();
        expect(adjust.value.section, section);
        expect(surface.canvas!.tool, surface.colours);
      }
    });
  });

  group('a frame that is always there', () {
    test('is the tool it opens in, with the bars around it', () async {
      final SurfaceDriver(:surface) = await SurfaceDriver.open(brief: _locked);
      expect(surface.home, EditTool.frame);
      expect(surface.value.isHome, isTrue);
      expect(surface.value.tool, EditTool.frame);
      expect(surface.canvas!.tool, surface.session.crop);
      expect((surface.bars.value, surface.panel.value), (1, 1));
    });

    test(
      'comes back after another tool, whichever way that was left',
      () async {
        for (final leave in [
          (EditSurfaceController it) => it.accept(),
          (EditSurfaceController it) => it.cancel(),
        ]) {
          final driver = await SurfaceDriver.open(brief: _locked)
            ..goInto(EditTool.brush);
          final SurfaceDriver(:surface) = driver;
          expect(surface.value.isHome, isFalse);
          expect(surface.bars.value, 0);
          expect(leave(surface), isTrue);
          driver.settle();
          expect(surface.value.isHome, isTrue);
          expect((surface.bars.value, surface.panel.value), (1, 1));
          expect(surface.canvas!.tool, surface.session.crop);
        }
      },
    );
  });

  group('where the policy rests in the crop', () {
    final policy = EditPolicy.$Android.copyWith(restsInCrop: true);

    test('a photo does, whatever its frame', () async {
      final driver = await SurfaceDriver.open(policy: policy);
      final SurfaceDriver(:surface) = driver;
      expect(surface.value.isHome, isTrue);
      expect((surface.bars.value, surface.picture.value), (1, 1));
      driver.goInto(EditTool.brush);
      surface.accept();
      driver.settle();
      expect(surface.value.isHome, isTrue);
      // It is no tool to accept: Done finishes the edit.
      expect(surface.accept(), isFalse);
    });

    test('one without the crop does not', () async {
      final SurfaceDriver(:surface) = await SurfaceDriver.open(
        brief: const EditBrief(tools: {EditTool.brush}),
        policy: policy,
      );
      expect(surface.home, isNull);
    });

    test('it is asked once, and only that of a desktop does', () async {
      final SurfaceDriver(:surface) = await SurfaceDriver.open(policy: policy);
      surface.policy = EditPolicy.$Android;
      expect(surface.home, EditTool.frame);
      expect(
        [
          EditPolicy.$Android,
          EditPolicy.$IOS,
          EditPolicy.$Desktop,
          EditPolicy.$Web,
        ].map((preset) => preset.restsInCrop),
        [false, false, true, false],
      );
    });
  });

  test("the policy's colours are the palette's", () async {
    final SurfaceDriver(:surface) = await SurfaceDriver.open(
      policy: EditPolicy.$Android.copyWith(
        colours: ColorPalette.desktopPresets,
        recentColours: const [],
      ),
    );
    expect(surface.palette.value.colors, ColorPalette.desktopPresets);
  });

  group('delete, duplicate and flip', () {
    test('are for what is selected, in the drawing', () async {
      final driver = await SurfaceDriver.open();
      final SurfaceDriver(:surface) = driver;
      final entities = surface.session.entities;
      expect(surface.delete(), isFalse);
      driver.goInto(EditTool.stickers);
      expect(surface.delete(), isFalse);
      driver.session.addSticker();
      await pumpEventQueue();
      expect(entities.selected, isNotNull);
      expect(surface.flip(), isTrue);
      expect(surface.duplicate(), isTrue);
      expect(entities.value.part!.entities, hasLength(2));
      expect(surface.delete(), isTrue);
      expect(entities.value.part!.entities, hasLength(1));
      // Not on the way out.
      entities.select(entities.value.part!.entities.single.id);
      surface.accept();
      expect(surface.delete(), isFalse);
    });

    test('not while a text is typed', () async {
      final driver = await SurfaceDriver.open()
        ..goInto(EditTool.text);
      final SurfaceDriver(:surface) = driver;
      surface.session.entities.addText();
      expect(
        surface.session.entities.value.phase,
        isA<EntitiesPhase$Editing>(),
      );
      expect(surface.delete(), isFalse);
      expect(surface.duplicate(), isFalse);
    });
  });

  group('the face detector', () {
    Future<AdjustController> openWith(
      Future<bool> Function(EditSource)? hasFace, {
      EditBrief brief = const EditBrief(tools: SessionDriver.photoTools),
    }) async {
      final driver = await SurfaceDriver.open(
        slots: EditSlots(hasFace: hasFace),
        brief: brief,
      );
      await pumpEventQueue();
      return driver.surface.session.adjust;
    }

    test('without one, and with no for an answer, there is no skin', () async {
      for (final ask in [null, (EditSource _) async => false]) {
        final adjust = await openWith(ask);
        expect(adjust.hasFace, isFalse);
        expect(adjust.tools, isNot(contains(AdjustTool.skin)));
      }
    });

    test('is asked once, about the original', () async {
      final asked = <EditSource>[];
      final adjust = await openWith((photo) async {
        asked.add(photo);
        return true;
      });
      expect(asked, hasLength(1));
      expect(adjust.tools, contains(AdjustTool.skin));
    });

    test('is not asked where the colours are not offered', () async {
      await openWith(
        (_) => fail('Nobody needs to know.'),
        brief: const EditBrief(tools: {EditTool.frame}),
      );
    });

    test('one that fails is reported and costs only the skin', () async {
      final recorder = RecordingDiagnostics.install();
      final driver = await SurfaceDriver.open(
        slots: EditSlots(hasFace: (_) async => throw StateError('no model')),
      );
      await pumpEventQueue();
      expect(
        recorder.events.single,
        isMpxEvent(
          op: EditOp.hostFailed,
          fields: {'what': 'face'},
          error: isStateError,
        ),
      );
      expect(driver.surface.enter(EditTool.adjust), isTrue);
    });

    test('an answer after the surface has gone is dropped', () async {
      final answer = Completer<bool>();
      final driver = await SurfaceDriver.open(
        slots: EditSlots(hasFace: (_) => answer.future),
      );
      driver.surface.dispose();
      answer.complete(true);
      await pumpEventQueue();
      expect(driver.session.session.adjust.hasFace, isFalse);
    });
  });

  group('dropping changes', () {
    test('staying keeps the tool, discarding leaves it', () async {
      final driver = await SurfaceDriver.open()
        ..goInto(EditTool.brush);
      driver.session.addShape();
      final SurfaceDriver(:surface) = driver;

      surface.cancel();
      (surface.popups.value! as EditPopup$Discard).answer(proceeds: false);
      await pumpEventQueue();
      expect(surface.value.tool, EditTool.brush);
      expect(driver.session.items, 1);

      surface.cancel();
      (surface.popups.value! as EditPopup$Discard).answer(proceeds: true);
      await pumpEventQueue();
      driver.settle();
      expect(surface.value.tool, isNull);
      expect(driver.session.items, 0);
    });

    test('without a surface to ask over the skin asks for the host', () async {
      final driver = await SurfaceDriver.open(
        platform: EditPlatform.iOS,
        slots: EditSlots(
          confirmDiscard: (_, _) => throw StateError('no place to ask at'),
        ),
      );
      driver.session.addShape();
      expect(driver.surface.close(), isTrue);
      expect(driver.surface.popups.value, isA<EditPopup$Discard>());
    });
  });

  group('popups', () {
    test('one at a time; the second gets no answer at once', () async {
      final popups = EditPopups();
      addTearDown(popups.dispose);
      final first = popups.show<int>((_, _) => throw StateError('not built'));
      expect(await popups.show<int>((_, _) => throw StateError('')), isNull);
      expect(await popups.askDiscard(EditDiscardReason.edit), isFalse);
      popups.close();
      expect(await first, isNull);
      expect(popups.close(), isFalse);
    });

    test('whoever waits when the surface goes gets no answer', () async {
      final popups = EditPopups();
      final asked = popups.askDiscard(EditDiscardReason.tool);
      popups.dispose();
      expect(await asked, isFalse);
      expect(await popups.askDiscard(EditDiscardReason.tool), isFalse);
    });
  });

  group('the end', () {
    test('a result is what the session made', () async {
      final driver = await SurfaceDriver.open();
      driver.session.addShape();
      expect(driver.surface.done(), isTrue);
      expect((await driver.surface.ended)?.recipe.paint, isNotNull);
      expect(driver.surface.isOver, isTrue);
    });

    test('a surface taken away has none', () async {
      final driver = await SurfaceDriver.open();
      driver.surface.dispose();
      expect(await driver.surface.ended, isNull);
    });

    test('one that fails is told, each time, and the edit goes on', () async {
      final driver = await SurfaceDriver.open();
      driver.session.addShape();
      driver.session.pixels.failure = const PixelEncodeFailed(
        PixelEncodeFailed.unwritable,
      );
      final SurfaceDriver(:surface) = driver;
      for (var i = 0; i < 2; i++) {
        surface.done();
        await pumpEventQueue(times: 200);
        expect(surface.notice.value, isA<EditNotice$NotFinished>());
        surface.dismissNotice();
      }
      expect(surface.enter(EditTool.brush), isTrue);
    });
  });

  test('a saved edit that cannot be read is told', () async {
    final session = SessionDriver(saved: utf8.encode('not a recipe'));
    final driver = SurfaceDriver(session);
    await session.session.loaded;
    expect(driver.surface.notice.value, isA<EditNotice$NotRestored>());
  });

  testWidgets('a notice goes by itself, the next one in its time', (
    tester,
  ) async {
    final driver = (await tester.runAsync(SurfaceDriver.open))!;
    final SurfaceDriver(:surface) = driver;
    surface.tell(const EditNotice.text('one'));
    await tester.pump(const Duration(seconds: 2));
    surface.tell(const EditNotice.text('two'));
    await tester.pump(const Duration(seconds: 2));
    expect(surface.notice.value, const EditNotice.text('two'));
    await tester.pump(const Duration(seconds: 1));
    expect(surface.notice.value, isNull);
  });
}
