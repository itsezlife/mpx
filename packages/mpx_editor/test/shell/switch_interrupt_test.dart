import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'surface_driver.dart';

/// Where the way is when something else is wanted. The surface rests in the
/// crop, as in a window.
enum _On {
  /// The crop's bar leaves for the brush.
  leavingHome,

  /// The brush's bars come.
  comingIn,

  /// The brush's bars leave for the crop.
  leavingTool,

  /// The crop's bar comes back.
  comingHome,
}

enum _Do { enterBrush, enterShapes, enterAdjust, accept, cancel, back, done }

const _part = Duration(milliseconds: 40);
const _leg = Duration(milliseconds: 100);

Future<SurfaceDriver> _bring(
  _On on, {
  EditSwitchTiming timing = EditSwitchTiming.$Desktop,
}) async {
  final driver = await SurfaceDriver.open(platform: EditPlatform.desktop);
  final SurfaceDriver(:surface) = driver;
  surface.timing = timing;
  expect(surface.value.isHome, isTrue);
  switch (on) {
    case _On.leavingHome:
      surface.enter(EditTool.brush);
    case _On.comingIn:
      surface
        ..enter(EditTool.brush)
        ..advance(_leg);
    case _On.leavingTool:
      driver.goInto(EditTool.brush);
      surface.accept();
    case _On.comingHome:
      driver.goInto(EditTool.brush);
      surface
        ..accept()
        ..advance(_leg);
  }
  surface.advance(_part);
  return driver;
}

bool _pull(EditSurfaceController surface, _Do what) => switch (what) {
  _Do.enterBrush => surface.enter(EditTool.brush),
  _Do.enterShapes => surface.enter(EditTool.shapes),
  _Do.enterAdjust => surface.enter(EditTool.adjust),
  _Do.accept => surface.accept(),
  _Do.cancel => surface.cancel(),
  _Do.back => surface.back(),
  _Do.done => surface.done(),
};

(double, double, double) _shares(EditSurfaceController surface) =>
    (surface.bars.value, surface.panel.value, surface.picture.value);

void main() {
  // Where it ends; '.' is a command that is dropped, and the way goes on.
  const table = <_On, List<String>>{
    _On.leavingHome: [
      'brush',
      'shapes',
      'adjust',
      'frame',
      'frame',
      'frame',
      '.',
    ],
    _On.comingIn: ['brush', 'shapes', 'adjust', 'frame', 'frame', 'frame', '.'],
    _On.leavingTool: ['brush', 'shapes', 'adjust', '.', '.', '.', '.'],
    _On.comingHome: ['brush', 'shapes', 'adjust', '.', '.', '.', '.'],
  };
  const ends = {
    _On.leavingHome: 'brush',
    _On.comingIn: 'brush',
    _On.leavingTool: 'frame',
    _On.comingHome: 'frame',
  };

  for (final MapEntry(key: on, value: cells) in table.entries) {
    group(on.name, () {
      for (final (index, cell) in cells.indexed) {
        final what = _Do.values[index];
        test('${what.name}: $cell', () async {
          final driver = await _bring(on);
          final SurfaceDriver(:surface) = driver;
          final before = _shares(surface);
          expect(surface.value.isResting, isFalse);

          final isTaken = _pull(surface, what);

          expect(isTaken, cell != '.');
          expect(surface.isOver, isFalse);
          expect(_shares(surface), before, reason: 'it goes on from there');
          driver.settle();
          final wanted = cell == '.' ? ends[on]! : cell;
          expect(surface.value.tool!.name, wanted);
          final isHome = wanted == 'frame';
          expect(surface.value.isHome, isHome);
          expect(surface.session.value, isA<EditSessionState$Editing>());
          expect(_shares(surface), (isHome ? 1.0 : 0.0, 1.0, 1.0));
          expect(
            surface.canvas!.tool,
            surface.value.mode == EditMode.colour
                ? surface.colours
                : surface.session.canvasTool,
          );
        });
      }
    });
  }

  test('nothing jumps, whatever is tapped at every frame', () async {
    final driver = await _bring(_On.leavingHome);
    final SurfaceDriver(:surface) = driver;
    final wanted = [
      EditTool.adjust,
      EditTool.frame,
      EditTool.brush,
      EditTool.frame,
      EditTool.shapes,
    ];
    var (bars, panel, picture) = _shares(surface);
    for (var i = 0; i < 60; i++) {
      if (i.isEven && i < 40) surface.enter(wanted[i ~/ 2 % wanted.length]);
      surface.advance(const Duration(milliseconds: 2));
      final now = _shares(surface);
      expect((now.$1 - bars).abs(), lessThan(0.25));
      expect((now.$2 - panel).abs(), lessThan(0.25));
      expect((now.$3 - picture).abs(), lessThan(0.25));
      (bars, panel, picture) = now;
    }
    driver.settle();
  });

  test('a part of the way takes a part of the time', () async {
    final driver = await _bring(_On.comingIn);
    final SurfaceDriver(:surface) = driver;
    final there = surface.panel.value;
    expect(there, inExclusiveRange(0.5, 1));
    surface
      ..cancel()
      ..advance(_leg * there * 0.99);
    expect(surface.value.phase, EditSurfacePhase.leaving);
    surface.advance(_leg * 0.02);
    expect(surface.value.phase, EditSurfacePhase.arriving);
  });

  test('a way that is not to be interrupted drops all of it', () async {
    for (final on in _On.values) {
      final driver = await _bring(
        on,
        timing: EditSwitchTiming.$Desktop.copyWith(isInterruptible: false),
      );
      for (final what in _Do.values) {
        expect(_pull(driver.surface, what), isFalse, reason: '$on $what');
      }
    }
  });

  test('less motion: every tool is there at once', () async {
    final driver = await _bring(_On.leavingHome, timing: EditSwitchTiming.none);
    final SurfaceDriver(:surface) = driver;
    expect(surface.value.isResting, isTrue);
    surface.accept();
    expect(surface.value.isResting, isTrue);
    expect(surface.value.isHome, isTrue);
  });
}
