import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'cutout_driver.dart';

/// Where the cutout may be when something is asked of it.
enum _State { nothingFound, found, cut, erasing, picking, cutting, stroking }

/// What is asked.
enum _Ask {
  startPick,
  tapSubject,
  tapBeside,
  stroke,
  secondFinger,
  setBrush,
  setOutline,
  removeCut,
  restore,
}

/// What comes of it.
enum _Then {
  /// Nothing at all.
  nothing,

  /// A finger is not taken: the canvas may use it.
  canvas,

  /// The subjects show their contours.
  picks,

  /// A subject is cut out: one step.
  cuts,

  /// One stroke more on the mask: one step.
  strokes,

  /// The stroke goes without a trace.
  drops,

  /// The brush is in hand.
  brush,

  /// The outline is on: one step.
  outline,

  /// The cutout is away: one step.
  removed,

  /// It is as it was given, without a step.
  restored,
}

const _n = _Then.nothing;

/// States down, asks across.
const _table = <_State, List<_Then>>{
  //                   startPick     tapSubject     tapBeside      stroke         secondFinger   setBrush     setOutline     removeCut      restore
  _State.nothingFound: [
    _n, _Then.canvas, _Then.canvas, _Then.canvas, _Then.canvas, //
    _Then.brush, _Then.outline, _n, _Then.restored,
  ],
  _State.found: [
    _Then.picks, _Then.canvas, _Then.canvas, _Then.canvas, _Then.canvas, //
    _Then.brush, _Then.outline, _n, _Then.restored,
  ],
  _State.cut: [
    _n, _Then.canvas, _Then.canvas, _Then.canvas, _Then.canvas, //
    _Then.brush, _Then.outline, _Then.removed, _Then.restored,
  ],
  _State.erasing: [
    _Then.picks, _Then.strokes, _Then.strokes, _Then.strokes, //
    _Then.canvas, _Then.brush, _Then.outline, _n, _Then.restored,
  ],
  _State.picking: [
    _n, _Then.cuts, _n, _n, _Then.canvas, //
    _Then.brush, _Then.outline, _n, _Then.restored,
  ],
  _State.cutting: [
    _n, _n, _n, _n, _Then.canvas, _n, _n, _n, _Then.restored, //
  ],
  _State.stroking: [
    _n, _Then.canvas, _Then.canvas, _Then.canvas, _Then.drops, //
    _n, _n, _n, _Then.restored,
  ],
};

void main() {
  final other = CutoutPart(outline: 0.25);

  Future<CutoutDriver> driverIn(_State state) async {
    final driver = CutoutDriver();
    if (state != _State.nothingFound) await driver.look();
    switch (state) {
      case _State.nothingFound || _State.found:
        break;
      case _State.cut:
        await driver.cut();
      case _State.erasing:
        driver.cutout.setBrush(MaskMode.erase);
      case _State.picking:
        driver.cutout.startPick();
      case _State.cutting:
        driver.picture.gate = Completer();
        driver.cutout.startPick();
        driver.tap(80, 80);
      case _State.stroking:
        driver.cutout.setBrush(MaskMode.erase);
        driver
          ..down(100, 100, id: 7)
          ..move(140, 100, id: 7);
    }
    driver.events.clear();
    return driver;
  }

  for (final MapEntry(key: state, value: row) in _table.entries) {
    for (final (index, then) in row.indexed) {
      final ask = _Ask.values[index];
      test('${state.name}: ${ask.name} -> ${then.name}', () async {
        final driver = await driverIn(state);
        final cutout = driver.cutout;
        final before = cutout.value;
        bool? isTaken;

        switch (ask) {
          case _Ask.startPick:
            cutout.startPick();
          case _Ask.tapSubject:
            isTaken = driver.down(300, 180);
            if (isTaken) driver.up(300, 180);
          case _Ask.tapBeside:
            isTaken = driver.down(200, 20);
            if (isTaken) driver.up(200, 20);
          case _Ask.stroke:
            isTaken = driver.down(20, 20);
            if (isTaken) {
              driver
                ..move(200, 200)
                ..up(200, 200);
            }
          case _Ask.secondFinger:
            // As the canvas does it: what the tool refuses takes its first
            // pointer away.
            if (state != _State.stroking) driver.down(20, 20);
            isTaken = driver.down(200, 200, id: 2);
            cutout
              ..pointerCancel(1)
              ..pointerCancel(7);
          case _Ask.setBrush:
            cutout.setBrush(MaskMode.restore);
          case _Ask.setOutline:
            cutout.toggleOutline();
          case _Ask.removeCut:
            cutout.removeCut();
          case _Ask.restore:
            cutout.restore(other);
        }
        if (then == _Then.cuts) {
          cutout.advance(const Duration(seconds: 1));
          await driver.pump();
        }

        final after = cutout.value;
        int steps() => driver.steps;
        switch (then) {
          case _Then.nothing:
            expect(after, before);
            expect(steps(), 0);
          case _Then.canvas:
            expect(isTaken, isFalse);
            expect(after, before);
            expect(steps(), 0);
          case _Then.picks:
            expect(after.phase, const CutoutPhase$Picking());
            expect(after.brush, isNull);
            expect(steps(), 0);
          case _Then.cuts:
            expect(after.isCut, isTrue);
            expect(after.phase, const CutoutPhase$Idle());
            expect(driver.picture.masks.single, [CutoutDriver.subjects[1]]);
            expect(steps(), 1);
          case _Then.strokes:
            expect(after.part!.strokes, hasLength(1));
            expect(steps(), 1);
          case _Then.drops:
            expect(isTaken, isFalse);
            expect(after.part, isNull);
            expect(after.phase, const CutoutPhase$Idle());
            expect(after.brush, MaskMode.erase);
            expect(steps(), 0);
          case _Then.brush:
            expect(after.brush, MaskMode.restore);
            expect(after.phase, const CutoutPhase$Idle());
            expect(after.part, before.part);
            expect(steps(), 0);
          case _Then.outline:
            expect(after.part!.outline, 0.5);
            expect(after.part!.baseMask, before.part?.baseMask);
            expect(after.brush, isNull);
            expect(after.phase, const CutoutPhase$Idle());
            expect(steps(), 1);
          case _Then.removed:
            expect(after.part, isNull);
            expect(after.canPick, isTrue);
            expect(steps(), 1);
          case _Then.restored:
            expect(after.part, other);
            expect(after.phase, const CutoutPhase$Idle());
            expect(steps(), 0);
            driver.picture.gate?.complete();
            await driver.pump();
            expect(cutout.value.part, other, reason: 'a late mask is dropped');
        }
      });
    }
  }
}
