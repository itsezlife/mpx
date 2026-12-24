import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../session/session_driver.dart';
import 'surface_driver.dart';

/// Where the surface is when a command comes. One shape was painted before,
/// wherever it got as far.
enum _At {
  loading,
  outside,
  typing,
  leavingBars,
  goingIn,
  inTool,
  gesture,
  picking,
  goingOut,
  comingBack,
  home,
  prompt,
  menu,
  finishing,
  closed,
  failed,
}

enum _On { enter, enterSame, accept, cancel, undo, done, close, back }

const _half = Duration(milliseconds: 100);
const _leg = Duration(milliseconds: 200);

Future<SurfaceDriver> _bring(_At at) async {
  if (at == _At.loading) return SurfaceDriver(SessionDriver());
  if (at == _At.failed) {
    final session = SessionDriver(
      item: const EditItem.photo(EditSource.file('/nowhere/at/all.jpg')),
    );
    final driver = SurfaceDriver(session);
    await session.session.loaded;
    return driver;
  }
  final driver = await SurfaceDriver.open(
    brief: at == _At.home
        ? const EditBrief(
            tools: SessionDriver.photoTools,
            frame: CropFrame.locked(ratio: 1),
          )
        : const EditBrief(tools: SessionDriver.photoTools),
  );
  final SurfaceDriver(:surface, :session) = driver;
  session.addShape();
  switch (at) {
    case _At.loading || _At.failed || _At.outside || _At.home:
      break;
    case _At.typing:
      surface.isTyping = true;
    case _At.leavingBars:
      surface
        ..enter(EditTool.brush)
        ..advance(_half);
    case _At.goingIn:
      surface
        ..enter(EditTool.brush)
        ..advance(_leg)
        ..advance(_half);
    case _At.inTool:
      driver.goInto(EditTool.brush);
    case _At.gesture:
      driver.goInto(EditTool.brush);
      session.holdStroke();
    case _At.picking:
      driver.goInto(EditTool.stickers);
      unawaited(
        session.session.entities.pick(() => Completer<EntityPick?>().future),
      );
    case _At.goingOut:
      driver.goInto(EditTool.brush);
      surface
        ..accept()
        ..advance(_half);
    case _At.comingBack:
      driver.goInto(EditTool.brush);
      surface
        ..accept()
        ..advance(_leg)
        ..advance(_half);
    case _At.prompt:
      driver.goInto(EditTool.brush);
      session.addShape();
      surface.cancel();
    case _At.menu:
      driver.goInto(EditTool.brush);
      unawaited(surface.popups.show<Object>((_, _) => throw StateError('')));
    case _At.finishing:
      session.pixels.hold = true;
      surface.done();
    case _At.closed:
      surface.close();
  }
  return driver;
}

bool _pull(EditSurfaceController surface, _On on) => switch (on) {
  _On.enter => surface.enter(EditTool.adjust),
  _On.enterSame => surface.enter(EditTool.shapes),
  _On.accept => surface.accept(),
  _On.cancel => surface.cancel(),
  _On.undo => surface.undo(),
  _On.done => surface.done(),
  _On.close => surface.close(),
  _On.back => surface.back(),
};

/// What the surface is at: the session, then the tool that shows and where it
/// is on its way.
String _read(SurfaceDriver driver) {
  final surface = driver.surface;
  final EditSurfaceState(:tool, :phase, :isHome) = surface.value;
  final session = switch (surface.session.value) {
    EditSessionState$Loading() => 'loading',
    EditSessionState$Editing(:final tool) =>
      '${tool?.name ?? '-'}/${driver.session.items}',
    EditSessionState$Finishing() => 'finishing',
    EditSessionState$Closed() => 'closed',
    EditSessionState$Failed() => 'failed',
  };
  return [
    session,
    tool?.name ?? '-',
    if (isHome) 'home',
    if (phase != EditSurfacePhase.resting) phase.name,
    if (surface.popups.value != null) 'popup',
    if (surface.isOver) 'over',
  ].join(' ');
}

void main() {
  // '.' is a command dropped: the surface says so and nothing changes.
  const table = <_At, List<String>>{
    // enter, same mode, accept, cancel, undo, done, close, back
    _At.loading: [
      '.',
      '.',
      '.',
      '.',
      '.',
      '.',
      'closed - over',
      'closed - over',
    ],
    _At.outside: [
      'adjust/1 - leaving',
      'shapes/1 - leaving',
      '.',
      '.',
      // Offered in the paint only, on this platform.
      '.',
      'finishing -',
      'closed - over',
      'closed - over',
    ],
    _At.typing: [
      '.',
      '.',
      '.',
      '.',
      // Offered in the paint only, on this platform.
      '.',
      'finishing -',
      'closed - over',
      'closed - over',
    ],
    _At.leavingBars: ['.', '.', '.', '.', '.', '.', '.', '.'],
    _At.goingIn: ['.', '.', '.', '.', '.', '.', '.', '.'],
    _At.inTool: [
      'adjust/1 brush leaving',
      'shapes/1 shapes',
      '-/1 brush leaving',
      '-/1 brush leaving',
      // The step before the tool is not the tool's.
      '.',
      '.',
      '.',
      '-/1 brush leaving',
    ],
    // A gesture is in the way of all but the way out, which drops it.
    _At.gesture: [
      '.',
      '.',
      '.',
      'brush/2 brush popup',
      '.',
      '.',
      '.',
      'brush/2 brush popup',
    ],
    _At.picking: ['.', '.', '.', '.', '.', '.', '.', '.'],
    _At.goingOut: ['.', '.', '.', '.', '.', '.', '.', '.'],
    _At.comingBack: ['.', '.', '.', '.', '.', '.', '.', '.'],
    _At.home: [
      'adjust/1 frame home leaving',
      'shapes/1 frame home leaving',
      '.',
      '.',
      '.',
      'finishing frame home',
      'closed frame home over',
      'closed frame home over',
    ],
    _At.prompt: ['.', '.', '.', '.', '.', '.', '.', 'brush/2 brush'],
    _At.menu: ['.', '.', '.', '.', '.', '.', '.', 'brush/1 brush'],
    _At.finishing: ['.', '.', '.', '.', '.', '.', '.', '-/1 -'],
    _At.closed: ['.', '.', '.', '.', '.', '.', '.', '.'],
    _At.failed: [
      '.',
      '.',
      '.',
      '.',
      '.',
      '.',
      'failed - over',
      'failed - over',
    ],
  };

  for (final MapEntry(key: at, value: cells) in table.entries) {
    group(at.name, () {
      for (final (index, cell) in cells.indexed) {
        final on = _On.values[index];
        test('${on.name}: $cell', () async {
          final driver = await _bring(at);
          final before = _read(driver);

          final taken = _pull(driver.surface, on);

          expect(_read(driver), cell == '.' ? before : cell);
          expect(taken, cell != '.');
        });
      }
    });
  }

  test('the table has every state', () {
    expect(table.keys, _At.values);
  });

  group('a change under way is asked about before it is dropped', () {
    // Who asks, when the user leaves a changed colour tool, crop and paint, and
    // when a changed editor is closed. Null for the crop where the surface
    // rests in it: it is left with the editor.
    const rows = {
      EditPlatform.android: (
        adjust: true,
        crop: false,
        paint: true,
        close: false,
      ),
      EditPlatform.iOS: (adjust: false, crop: false, paint: false, close: true),
      EditPlatform.macOS: (
        adjust: false,
        crop: null,
        paint: false,
        close: false,
      ),
      EditPlatform.desktop: (
        adjust: false,
        crop: null,
        paint: false,
        close: false,
      ),
      EditPlatform.web: (adjust: false, crop: false, paint: false, close: true),
    };
    for (final MapEntry(key: platform, value: row) in rows.entries) {
      test(platform.name, () async {
        Future<bool> asks(
          EditTool tool,
          void Function(SessionDriver) change,
        ) async {
          final driver = await SurfaceDriver.open(platform: platform);
          driver.goInto(tool);
          expect(driver.surface.cancel(), isTrue);
          expect(driver.surface.popups.value, isNull, reason: 'no change');
          driver
            ..settle()
            ..goInto(tool);
          change(driver.session);
          driver.surface.cancel();
          return driver.surface.popups.value != null;
        }

        expect((
          adjust: await asks(
            EditTool.adjust,
            (it) => it.session.adjust.setValue(AdjustTool.contrast, 0.4),
          ),
          crop:
              (await SurfaceDriver.open(platform: platform)).surface.home ==
                  EditTool.frame
              ? null
              : await asks(EditTool.frame, (it) => it.session.crop.turn()),
          paint: await asks(EditTool.brush, (it) => it.addShape()),
          close: await () async {
            final driver = await SurfaceDriver.open(platform: platform);
            driver.session.addShape();
            driver.surface.close();
            return driver.surface.popups.value != null;
          }(),
        ), row);
      });
    }
  });
}
