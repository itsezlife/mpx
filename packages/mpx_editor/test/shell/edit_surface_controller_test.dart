import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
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
      final errors = <Object>[];
      final driver = await _reporting(errors, () async {
        final driver = await SurfaceDriver.open(
          slots: EditSlots(hasFace: (_) async => throw StateError('no model')),
        );
        await pumpEventQueue();
        return driver;
      });
      expect(errors.single, isA<StateError>());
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

    test("a host's own question is asked in its place, once", () async {
      final answer = Completer<bool>();
      final asked = <EditDiscardReason>[];
      final driver = await SurfaceDriver.open(
        platform: EditPlatform.iOS,
        slots: EditSlots(
          confirmDiscard: (reason) {
            asked.add(reason);
            return answer.future;
          },
        ),
      );
      driver.session.addShape();
      final SurfaceDriver(:surface) = driver;

      expect(surface.close(), isTrue);
      expect(surface.close(), isFalse);
      expect(surface.enter(EditTool.brush), isFalse);
      expect(surface.done(), isFalse);
      expect(asked, [EditDiscardReason.edit]);
      expect(surface.popups.value, isNull);

      answer.complete(true);
      expect(await surface.ended, isNull);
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

Future<T> _reporting<T>(List<Object> errors, Future<T> Function() body) async {
  final old = FlutterError.onError;
  FlutterError.onError = (details) => errors.add(details.exception);
  try {
    return await body();
  } finally {
    FlutterError.onError = old;
  }
}
