import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'crop_driver.dart';

/// The platforms of the behaviour table, a column each.
enum _On {
  android(CropPolicy.$Android, CropMotion.$Android),
  iOS(CropPolicy.$IOS, CropMotion.$IOS),
  desktop(CropPolicy.$Desktop, CropMotion.$Desktop),
  web(CropPolicy.$Web, CropMotion.$Web);

  const _On(this.policy, this.motion);

  final CropPolicy policy;
  final CropMotion motion;
}

/// One row: what a trigger gives on each platform.
void _row<T>(
  String trigger, {
  required T android,
  required T iOS,
  required T desktop,
  required T web,
  required T Function(
    CropDriver Function({
      GeometryPart? geometry,
      CropFrame frame,
      EditSourceKind kind,
      EditAngle? suggestedAngle,
    })
    on,
  )
  read,
}) {
  final expected = {
    _On.android: android,
    _On.iOS: iOS,
    _On.desktop: desktop,
    _On.web: web,
  };
  for (final MapEntry(key: platform, :value) in expected.entries) {
    test('$trigger: ${platform.name}', () {
      final result = read(
        ({
          geometry,
          frame = const CropFrame.free(),
          kind = EditSourceKind.photo,
          suggestedAngle,
        }) => CropDriver(
          platform.policy,
          motion: platform.motion,
          geometry: geometry,
          frame: frame,
          kind: kind,
          suggestedAngle: suggestedAngle,
        ),
      );
      expect(result, value);
    });
  }
}

const _square = CropFrame.locked(ratio: 1, shape: CropShape.ellipse());
const _inside = Offset(200, 200);

void main() {
  final half = CropDriver.half;

  _row(
    'a drag inside moves the picture under the frame, or the frame',
    // 40 px of a picture at 0.2, against 40 px of a frame at 0.1.
    android: const (1800.0, false),
    iOS: const (1800.0, false),
    desktop: const (2400.0, true),
    web: const (1800.0, false),
    read: (on) {
      // The slop is another row.
      final driver = on(geometry: half)
        ..crop.policy = on().crop.policy.copyWith(panSlop: 0);
      final before = driver.scene.frame;
      driver.drag(_inside, const Offset(40, 0));
      return (driver.part.center.x, driver.scene.frame != before);
    },
  );

  _row(
    'how far a finger goes before it pans',
    android: 1,
    iOS: 10,
    desktop: 0,
    web: 0,
    read: (on) {
      final driver = on(geometry: half);
      driver.crop.pointerDown(const CanvasPointer(1, _inside));
      var way = 0;
      while (driver.phase is CropPhase$Idle && way < 50) {
        way++;
        driver.crop.pointerMove(
          CanvasPointer(1, _inside + Offset(way.toDouble(), 0)),
        );
      }
      return way - 1;
    },
  );

  _row(
    'a pan 400 px past the edge, and the way back',
    android: const (400, true),
    iOS: const (142, true),
    desktop: const (0, false),
    web: const (100, true),
    read: (on) {
      final driver = on(geometry: half)
        ..crop.policy = on().crop.policy.copyWith(panSlop: 0);
      final isOver = driver.crop.manner == CropManner.frameOverPicture;
      driver.drag(_inside, Offset(isOver ? -600 : 600, 0));
      final edge = driver.scene.toCanvas(SourcePoint(0, 1500)).dx;
      final gap = (edge - driver.scene.frame.left).round();
      expect(driver.part.center.x, 1000, reason: 'the recipe is covered');
      driver.up();
      return (gap, driver.phase is CropPhase$Settling);
    },
  );

  _row(
    'the picture over its frame again after a pan, in ms',
    android: 200,
    iOS: inInclusiveRange(200, 700),
    desktop: 0,
    web: 120,
    read: (on) {
      final driver = on(geometry: half)
        ..drag(_inside, const Offset(600, 0))
        ..up();
      return driver.settle();
    },
  );

  _row(
    'the largest zoom of a pinch',
    android: 30,
    iOS: 10,
    desktop: null,
    web: 20,
    read: (on) {
      final driver = on()
        ..pinch(1000)
        ..liftBoth()
        ..settle();
      final zoom = 4000 / driver.part.size.width;
      return zoom == 1 ? null : zoom.round();
    },
  );

  _row(
    'a scroll zooms by a tenth',
    android: const (1.0, 1.0),
    iOS: const (1.0, 1.0),
    desktop: const (1.0, 1.1),
    web: const (1.1, 1.1),
    read: (on) {
      double zoom(CropFrame frame) {
        final driver = on(frame: frame)
          ..crop.scroll(Offset.zero, const Offset(0, 1))
          ..pass(300);
        final height = driver.part.size.height;
        return (3000 / height * 100).round() / 100;
      }

      return (zoom(const CropFrame.free()), zoom(_square));
    },
  );

  _row(
    'the handles: free, locked by the user, fixed by the scenario',
    android: const ('all', 'all', 'none'),
    iOS: const ('all', 'all', 'none'),
    desktop: const ('all', 'corners', 'none'),
    web: const ('all', 'all', 'none'),
    read: (on) {
      String read(CropDriver driver) {
        final handles = driver.scene.handles.keys;
        return switch (handles.length) {
          0 => 'none',
          4 when handles.every((handle) => handle.isCorner) => 'corners',
          8 => 'all',
          _ => '$handles',
        };
      }

      return (
        read(on()),
        read(
          on()
            ..crop.setRatio(const CropRatio.of(1, 1))
            ..settle(),
        ),
        read(on(frame: _square)),
      );
    },
  );

  _row(
    'the box of a handle',
    android: 32,
    iOS: 44,
    desktop: 10,
    web: 10,
    read: (on) => on().scene.handles[CropHandle.topLeft]!.width,
  );

  _row(
    'the smallest side a handle leaves, for a photo and a video',
    android: const (32.0, 64.0),
    iOS: const (44.0, 44.0),
    desktop: const (20.0, 20.0),
    // Its zoom limit is what bounds it: 1/20 of the picture.
    web: const (15.0, 15.0),
    read: (on) {
      double side(EditSourceKind kind) {
        final driver = on(kind: kind);
        final frame = driver.scene.frame;
        driver.drag(frame.bottomRight, const Offset(-900, -900));
        return (driver.scene.frame.height * 10).round() / 10;
      }

      return (side(EditSourceKind.photo), side(EditSourceKind.video));
    },
  );

  _row(
    'the frame after a handle: the wait and the way back, in ms',
    android: const [0, 300, true],
    iOS: [1000, inInclusiveRange(200, 700), true],
    desktop: const [0, 0, false],
    web: const [0, 200, true],
    read: (on) {
      final driver = on();
      final frame = driver.scene.frame;
      driver
        ..drag(frame.bottomRight, const Offset(-200, 0))
        ..up();
      final held = driver.scene.frame;
      var wait = 0;
      while (driver.phase is CropPhase$Idle && wait < 2000) {
        driver.pass(10);
        wait += 10;
      }
      if (wait == 2000) wait = 0;
      final way = driver.settle();
      return [wait, way, driver.scene.frame != held];
    },
  );

  _row(
    'the wheel, for a photo and a video',
    android: const (45.0, 45.0),
    iOS: const (45.0, null),
    desktop: const (null, null),
    web: const (90.0, 90.0),
    read: (on) {
      double? range(EditSourceKind kind) {
        final driver = on(kind: kind);
        if (!driver.crop.startWheel()) return null;
        driver.crop.moveWheel(-10000);
        return driver.scene.angle;
      }

      return (range(EditSourceKind.photo), range(EditSourceKind.video));
    },
  );

  _row(
    'notches felt from 0 to 10 degrees',
    android: 4,
    iOS: 0,
    desktop: 0,
    web: 0,
    read: (on) {
      final driver = on()..crop.startWheel();
      final pixel = driver.crop.policy.wheel.degreesPerPixel;
      for (var degrees = 0.0; degrees < 10.05; degrees += 0.1) {
        driver.crop.moveWheel(-0.1 / pixel);
      }
      return driver.events.whereType<CropEvent$Notch>().length;
    },
  );

  _row(
    'an angle of 0.04 degrees reads as 0',
    android: true,
    iOS: false,
    desktop: true,
    web: false,
    read: (on) {
      final driver = on()..wheel(0.04);
      return driver.crop.value.angle == EditAngle.zero;
    },
  );

  _row(
    'a wheel held at 5 degrees after 400 ms',
    android: 5,
    iOS: 5,
    desktop: 0,
    web: 0,
    read: (on) {
      final driver = on()..crop.startWheel();
      final pixel = driver.crop.policy.wheel.degreesPerPixel;
      driver.crop
        ..moveWheel(-20 / pixel)
        ..moveWheel(15 / pixel);
      driver.pass(420);
      return driver.scene.angle.round();
    },
  );

  _row(
    'a quarter turn of a flipped, turned half: turns, angle, width, flip',
    android: const (3, 0.0, 4000.0, true),
    iOS: const (3, 10.0, 2000.0, true),
    desktop: const (1, 10.0, 2000.0, true),
    web: const (3, 0.0, 4000.0, true),
    read: (on) {
      final driver =
          on(
              geometry: half.copyWith(
                angle: EditAngle.degrees(10),
                mirrored: true,
              ),
            )
            ..crop.turn()
            ..settle();
      final part = driver.part;
      return (
        part.quarterTurns,
        part.angle.degrees,
        part.size.width,
        part.mirrored,
      );
    },
  );

  _row(
    'a quarter turn in ms: of a half, and of the whole picture',
    android: const [500, 250],
    iOS: [inInclusiveRange(200, 700), inInclusiveRange(200, 700)],
    desktop: const [0, 0],
    web: const [200, 200],
    read: (on) => [
      (on(geometry: half)..crop.turn()).settle(),
      (on()..crop.turn()).settle(),
    ],
  );

  _row(
    'the lock after a quarter turn, as it stands',
    android: null,
    iOS: EditRatio(2, 3),
    desktop: EditRatio(2, 3),
    web: EditRatio(3, 2),
    read: (on) {
      final driver = on()
        ..crop.setRatio(const CropRatio.of(3, 2))
        ..settle()
        ..crop.turn()
        ..settle();
      return driver.crop.value.ratio;
    },
  );

  _row(
    'a flip in ms',
    android: 250,
    iOS: 0,
    desktop: 0,
    web: 200,
    read: (on) => (on()..crop.mirror()).settle(),
  );

  const mobile = '0:0 1:1 3:2 5:3 4:3 5:4 7:5 16:9';
  const mobileStanding = '0:0 1:1 2:3 3:5 3:4 4:5 5:7 9:16';
  const desktop = '0:0 1:1 3:2 16:9 3:4 9:16 free';
  const web = 'free 0:0 1:1 3:2 2:3 4:3 3:4 5:4 4:5 7:5 5:7 16:9 9:16';
  _row(
    'the ratio list over a lying and a standing frame',
    android: const (mobile, mobileStanding),
    iOS: const (mobile, mobileStanding),
    desktop: const (desktop, desktop),
    web: const (web, web),
    read: (on) {
      String read(CropDriver driver) => [
        for (final ratio in driver.crop.ratios)
          switch (ratio) {
            CropRatio$Free() => 'free',
            CropRatio$Original() => '0:0',
            CropRatio$Of(:final width, :final height) => '$width:$height',
          },
      ].join(' ');

      return (
        read(on()),
        read(
          on()
            ..crop.turn()
            ..settle(),
        ),
      );
    },
  );

  _row(
    'the ratio control pressed while locked unlocks',
    android: const (false, false),
    iOS: const (false, true),
    desktop: const (false, false),
    web: const (false, false),
    read: (on) {
      final driver = on();
      final free = driver.crop.unlockRatio();
      driver
        ..crop.setRatio(const CropRatio.of(1, 1))
        ..settle();
      final locked = driver.crop.unlockRatio();
      expect(driver.crop.value.ratio, locked ? null : EditRatio(1, 1));
      return (free, locked);
    },
  );

  _row(
    'the grid: at rest, on a pan, on a handle, on the wheel',
    android: const [
      CropGrid.none,
      CropGrid.thirds,
      CropGrid.thirds,
      CropGrid.fine,
    ],
    iOS: const [CropGrid.none, CropGrid.thirds, CropGrid.thirds, CropGrid.fine],
    desktop: const [
      CropGrid.none,
      CropGrid.thirds,
      CropGrid.thirds,
      CropGrid.none,
    ],
    web: const [
      CropGrid.thirds,
      CropGrid.thirds,
      CropGrid.thirds,
      CropGrid.thirds,
    ],
    read: (on) => [
      on(geometry: half),
      on(geometry: half)..drag(_inside, const Offset(30, 0)),
      on()..drag(const Offset(0, 50), const Offset(9, 9)),
      on()
        ..crop.startWheel()
        ..crop.moveWheel(9),
    ].map((driver) => driver.scene.grid).toList(),
  );

  _row(
    'the grid of a press alone: held, and once it is lifted',
    android: const (false, false),
    iOS: const (false, false),
    desktop: const (true, false),
    web: null,
    read: (on) {
      final driver = on(geometry: half);
      if (driver.scene.grid != CropGrid.none) return null;
      driver.crop.pointerDown(const CanvasPointer(1, _inside));
      final held = driver.scene.grid != CropGrid.none;
      driver
        ..up()
        ..pass(100);
      return (held, driver.scene.grid != CropGrid.none);
    },
  );

  _row(
    'the grid after a pan: still there, then gone, in ms',
    android: const (200, 400),
    iOS: const (1000, 1200),
    desktop: const (0, 100),
    web: null,
    read: (on) {
      final driver = on(geometry: half)
        ..drag(_inside, const Offset(30, 0))
        ..pass(500)
        ..up();
      if (driver.scene.grid == CropGrid.none || driver.scene.gridOpacity < 1) {
        return null;
      }
      var full = 0;
      while (driver.scene.gridOpacity == 1 && full < 3000) {
        driver.pass(10);
        full += 10;
      }
      if (full == 3000) return null;
      var gone = full;
      while (driver.scene.gridOpacity > 0) {
        driver.pass(10);
        gone += 10;
      }
      return (full - 10, gone);
    },
  );

  _row(
    'the reset: untouched, untouched with a suggested angle, changed',
    android: const [CropReset.none, CropReset.none, CropReset.reset],
    iOS: const [CropReset.none, CropReset.auto, CropReset.reset],
    desktop: const [CropReset.none, CropReset.none, CropReset.none],
    web: const [CropReset.none, CropReset.none, CropReset.none],
    read: (on) => [
      on(),
      on(suggestedAngle: EditAngle.degrees(3)),
      on()
        ..crop.mirror()
        ..settle(),
    ].map((driver) => driver.crop.value.reset).toList(),
  );

  _row(
    'a fixed frame: its place, the grid, no wheel, and the largest zoom',
    android: const (false, CropGrid.none, false, 30),
    iOS: const (false, CropGrid.none, false, 4),
    desktop: const (false, CropGrid.thirds, false, 10),
    web: const (false, CropGrid.none, false, 20),
    read: (on) {
      final driver = on(frame: _square);
      final frame = driver.scene.frame;
      driver
        ..drag(_inside, const Offset(40, 0))
        ..up()
        ..settle();
      final moved = driver.scene.frame != frame;
      driver.pinch(1000);
      final grid = driver.scene.grid;
      driver
        ..liftBoth()
        ..settle();
      return (
        moved,
        grid,
        driver.crop.hasWheel,
        (3000 / driver.part.size.width).round(),
      );
    },
  );

  test('a preset follows the environment, and a browser its input', () {
    CropPolicy at(EditPlatform platform, EditInputClass input) =>
        CropPolicy.forEnvironment(
          EditEnvironment(
            platform: platform,
            width: EditWidthClass.narrow,
            input: input,
          ),
        );

    expect(at(EditPlatform.macOS, EditInputClass.pointer), CropPolicy.$Desktop);
    expect(at(EditPlatform.web, EditInputClass.pointer), CropPolicy.$Web);
    expect(at(EditPlatform.web, EditInputClass.touch).handleExtent, 24);
    expect(
      at(EditPlatform.web, EditInputClass.touch).manner,
      CropManner.pictureUnderFrame,
    );
  });
}
