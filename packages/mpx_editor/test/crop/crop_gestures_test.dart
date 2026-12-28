import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'crop_driver.dart';

const _middle = Offset(200, 200);

void main() {
  final half = CropDriver.half;

  group('a pinch', () {
    test('keeps the point under the fingers', () {
      final driver = CropDriver(CropPolicy.$Android, geometry: half);
      const focus = Offset(260, 170);
      driver.crop
        ..pointerDown(CanvasPointer(1, focus - const Offset(20, 0)))
        ..pointerDown(CanvasPointer(2, focus + const Offset(20, 0)));
      // Whatever source point is there, find it by the picture's scale 0.2.
      final held = SourcePoint(2000 + 60 / 0.2, 1500 - 30 / 0.2);
      expect(driver.scene.toCanvas(held), within(distance: 0.1, from: focus));
      driver.crop
        ..pointerMove(
          CanvasPointer(1, focus - const Offset(50, 0) + const Offset(10, 5)),
        )
        ..pointerMove(
          CanvasPointer(2, focus + const Offset(50, 0) + const Offset(10, 5)),
        );

      expect(
        driver.scene.toCanvas(held),
        within(distance: 0.1, from: focus + const Offset(10, 5)),
      );
      expect(driver.part.size.width, closeTo(800, 1));
    });

    test('goes on as a pan with the finger that stays, as one step', () {
      final driver = CropDriver(CropPolicy.$Android, geometry: half)
        ..drag(_middle, const Offset(20, 0));
      driver.crop
        ..pointerDown(const CanvasPointer(2, Offset(300, 200)))
        ..pointerMove(const CanvasPointer(2, Offset(380, 200)))
        ..pointerUp(const CanvasPointer(1, Offset.zero));
      final before = driver.scene.toCanvas(SourcePoint(2000, 1500));
      driver.crop.pointerMove(const CanvasPointer(2, Offset(370, 200)));
      final after = driver.scene.toCanvas(SourcePoint(2000, 1500));

      expect(after - before, within(distance: 0.1, from: const Offset(-10, 0)));
      expect(driver.steps, 0);
      driver.crop.pointerUp(const CanvasPointer(2, Offset.zero));
      expect(driver.steps, 1);
    });

    test('that starts off the edge does not jump', () {
      for (final policy in [CropPolicy.$IOS, CropPolicy.$Web]) {
        final driver = CropDriver(policy, geometry: half)
          ..drag(_middle, const Offset(500, 0));
        final before = driver.scene.toCanvas(SourcePoint(0, 0));
        driver.crop
          ..pointerDown(const CanvasPointer(2, Offset(600, 200)))
          ..pointerMove(const CanvasPointer(2, Offset(600, 200)));
        final after = driver.scene.toCanvas(SourcePoint(0, 0));
        expect(after, within(distance: 0.5, from: before));
      }
    });

    test('from outside the picture comes back to cover the frame', () {
      final driver = CropDriver(CropPolicy.$Android, geometry: half)
        ..pinch(0.1);
      expect(driver.part.size.width, 4000, reason: 'the recipe is covered');
      driver
        ..liftBoth()
        ..settle();
      expect(driver.crop.value.geometry, isNull);
    });
  });

  test('a trackpad pans and zooms as two fingers do', () {
    final driver = CropDriver(CropPolicy.$Web, geometry: half);
    expect(driver.crop.startTransform(_middle), isTrue);
    driver.crop
      ..updateTransform(scale: 2)
      ..endTransform();
    expect(driver.part.size.width, closeTo(1000, 1));
    expect(driver.steps, 1);
  });

  group('a scroll', () {
    test('of many events is one step, closed to others until it pauses', () {
      final driver = CropDriver(CropPolicy.$Web);
      for (var i = 0; i < 5; i++) {
        driver.crop.scroll(Offset.zero, const Offset(0, 1));
        driver.pass(30);
      }
      expect(driver.steps, 0);
      expect(driver.crop.value.isReady, isFalse);
      driver.pass(200);
      expect(driver.crop.value.isReady, isTrue);
      expect(driver.steps, 1);
      expect(driver.part.size.width, closeTo(4000 / 1.61051, 1));
    });

    test('counts once in 20 ms', () {
      final driver = CropDriver(CropPolicy.$Web);
      for (var i = 0; i < 10; i++) {
        driver.crop.scroll(Offset.zero, const Offset(0, 1));
      }
      driver.pass(300);
      expect(driver.part.size.width, closeTo(4000 / 1.1, 1));
    });

    test('ends for the next command', () {
      final driver = CropDriver(CropPolicy.$Web)
        ..crop.scroll(Offset.zero, const Offset(0, 1))
        ..crop.mirror();
      expect(driver.steps, 2);
      expect(driver.part.mirrored, isTrue);
    });

    test('never shows past the picture', () {
      final driver = CropDriver(CropPolicy.$Web)
        ..crop.scroll(Offset.zero, const Offset(0, -1));
      driver.pass(300);
      expect(driver.crop.value.geometry, isNull);
      expect(driver.steps, 0);
    });
  });

  group('a handle', () {
    test('keeps the picture still and the opposite corner in place', () {
      final driver = CropDriver(CropPolicy.$Android);
      final before = driver.scene;
      driver.drag(before.frame.bottomRight, const Offset(-100, -60));

      expect(driver.scene.frame.topLeft, before.frame.topLeft);
      expect(
        driver.scene.toCanvas(SourcePoint(100, 100)),
        within(distance: 0.1, from: before.toCanvas(SourcePoint(100, 100))),
      );
      expect(driver.part.size.width, closeTo(3000, 1));
      expect(driver.part.size.height, closeTo(2400, 1));
    });

    test('pulled past the picture makes it larger to cover', () {
      final driver = CropDriver(CropPolicy.$Android);
      final before = driver.scene;
      driver.drag(before.frame.bottomCenter, const Offset(0, 300));

      expect(driver.scene.frame.bottom, 400);
      expect(driver.part.size.height, 3000);
      expect(driver.part.size.width, lessThan(4000));
    });

    test('over the picture stops at its edge', () {
      final driver = CropDriver(CropPolicy.$Desktop, geometry: half);
      expect(driver.scene.frame, const Rect.fromLTWH(100, 125, 200, 150));
      driver
        ..drag(const Offset(300, 275), const Offset(500, 500))
        ..up();
      expect(driver.scene.frame, const Rect.fromLTRB(100, 125, 400, 350));
      expect(driver.steps, 1);
    });

    test(
      'at a corner wins over the edge, the nearest corner over the other',
      () {
        final driver = CropDriver(CropPolicy.$Android);
        final frame = driver.scene.frame;
        expect(driver.crop.handleAt(frame.topLeft), CropHandle.topLeft);
        expect(driver.crop.handleAt(frame.topCenter), CropHandle.top);
        expect(driver.crop.handleAt(frame.center), isNull);

        final small = CropDriver(
          CropPolicy.$Desktop.copyWith(handleExtent: 44),
          geometry: half.copyWith(size: SourceSize(300, 300)),
        );
        final box = small.scene.frame;
        expect(
          small.crop.handleAt(box.topLeft + const Offset(10, 2)),
          CropHandle.topLeft,
        );
        expect(
          small.crop.handleAt(box.topRight - const Offset(10, 2)),
          CropHandle.topRight,
        );
      },
    );

    test('let go fills the area without a second step', () {
      final driver = CropDriver(CropPolicy.$IOS, motion: CropMotion.$IOS);
      driver
        ..drag(driver.scene.frame.bottomRight, const Offset(-200, 0))
        ..up();
      final kept = driver.part;
      expect(driver.crop.value.isReady, isTrue);
      driver.pass(1000);
      expect(driver.phase, const CropPhase$Settling(CropSettle.fill));
      driver.settle();

      expect(driver.scene.frame.height, 400);
      expect(driver.part, kept);
      expect(driver.steps, 1);
    });

    test('taken again before the wait is over starts it anew', () {
      final driver = CropDriver(CropPolicy.$IOS, motion: CropMotion.$IOS);
      driver
        ..drag(driver.scene.frame.bottomRight, const Offset(-200, 0))
        ..up()
        ..pass(900);
      driver
        ..drag(driver.scene.frame.bottomRight, const Offset(0, -20))
        ..pass(500);
      expect(driver.phase, isA<CropPhase$Resizing>());
      driver
        ..up()
        ..pass(900);
      expect(driver.phase, const CropPhase$Idle());
      driver.pass(200);
      expect(driver.phase, isA<CropPhase$Settling>());
    });
  });

  group('guards:', () {
    test('a burst of taps is one command', () {
      final taps = <String, void Function(CropController)>{
        'turn': (crop) => crop.turn(),
        'mirror': (crop) => crop.mirror(),
        'ratio': (crop) => crop.setRatio(
          crop.value.ratio == null
              ? const CropRatio.of(1, 1)
              : const CropRatio.of(3, 2),
        ),
      };
      for (final MapEntry(key: name, value: tap) in taps.entries) {
        final driver = CropDriver(CropPolicy.$Android, geometry: half);
        for (var i = 0; i < 6; i++) {
          tap(driver.crop);
          driver.pass(20);
        }
        driver.settle();
        expect(driver.steps, 1, reason: name);
      }
      final driver = CropDriver(
        CropPolicy.$IOS,
        motion: CropMotion.$IOS,
        suggestedAngle: EditAngle.degrees(5),
      );
      for (var i = 0; i < 6; i++) {
        driver.crop.reset();
      }
      expect(driver.crop.value.angle.degrees, 5, reason: 'auto, then no reset');
    });

    test('a pointer beside a held handle, and a third one, are not taken', () {
      final driver = CropDriver(CropPolicy.$Android);
      driver.drag(driver.scene.frame.bottomRight, const Offset(-40, 0));
      final held = driver.part;
      expect(driver.crop.pointerDown(const CanvasPointer(2, _middle)), isFalse);
      driver.crop.pointerMove(const CanvasPointer(2, Offset.zero));
      expect(driver.part, held);

      final other = CropDriver(CropPolicy.$Android)..pinch(2);
      expect(other.crop.pointerDown(const CanvasPointer(3, _middle)), isFalse);
    });

    test('nothing gets through while the crop settles', () {
      final driver = CropDriver(CropPolicy.$Android, geometry: half)
        ..crop.turn();
      final target = driver.crop.value;
      expect(target.isReady, isFalse);

      expect(driver.crop.pointerDown(const CanvasPointer(1, _middle)), isFalse);
      driver.crop.pointerMove(const CanvasPointer(1, Offset.zero));
      expect(driver.crop.startWheel(), isFalse);
      expect(driver.crop.startTransform(_middle), isFalse);
      expect(driver.crop.scroll(Offset.zero, const Offset(0, 1)), isFalse);
      driver.crop
        ..setAngle(EditAngle.degrees(9))
        ..reset();
      expect(driver.crop.value, target);

      driver.settle();
      expect(driver.crop.value.isReady, isTrue);
      // The finger that came too early stays out.
      driver.crop.pointerMove(const CanvasPointer(1, Offset.zero));
      expect(driver.crop.value.phase, const CropPhase$Idle());
    });

    test('the wheel and the fingers do not mix', () {
      final driver = CropDriver(CropPolicy.$Android, geometry: half)
        ..crop.startWheel();
      expect(driver.crop.value.isReady, isFalse);
      expect(driver.crop.pointerDown(const CanvasPointer(1, _middle)), isFalse);
      driver.crop
        ..turn()
        ..endWheel();
      expect(driver.steps, 0);

      driver.drag(_middle, const Offset(20, 0));
      expect(driver.crop.value.isReady, isFalse);
      expect(driver.crop.startWheel(), isFalse);
      driver.crop.turn();
      expect(driver.part.quarterTurns, 0);
    });

    test('a finger that waited through a turn pans from where it is', () {
      final driver = CropDriver(CropPolicy.$IOS, geometry: half);
      driver.crop
        ..pointerDown(const CanvasPointer(1, _middle))
        ..turn();
      driver.crop.pointerMove(const CanvasPointer(1, Offset(300, 300)));
      driver.settle();
      final before = driver.part.center;
      driver.crop.pointerMove(const CanvasPointer(1, Offset(305, 300)));
      expect(driver.part.center, before);
      driver.crop.pointerMove(const CanvasPointer(1, Offset(320, 300)));
      expect(driver.part.center, isNot(before));
    });

    test('numbers that are none are ignored', () {
      final driver = CropDriver(CropPolicy.$Web, geometry: half);
      final before = driver.part;
      driver.crop
        ..startTransform(_middle)
        ..updateTransform(scale: double.nan)
        ..updateTransform(scale: 0)
        ..updateTransform(pan: const Offset(double.infinity, 0))
        ..endTransform()
        ..scroll(Offset.zero, const Offset(0, double.nan));
      expect(
        driver.crop.pointerDown(const CanvasPointer(1, Offset.infinite)),
        isFalse,
      );
      expect(driver.part, before);
    });
  });

  group('steps:', () {
    test('a tap and a gesture back to its start are none', () {
      final driver = CropDriver(CropPolicy.$Android, geometry: half);
      driver.crop
        ..pointerDown(const CanvasPointer(1, _middle))
        ..pointerUp(const CanvasPointer(1, Offset.zero));
      driver
        ..drag(_middle, const Offset(50, 0))
        ..crop.pointerMove(CanvasPointer(1, _middle + const Offset(1, 0)))
        ..up();
      expect(driver.steps, 0);
    });

    test('comes with the crop it leaves, once the state has it', () {
      final driver = CropDriver(CropPolicy.$Android, geometry: half);
      GeometryPart? seen;
      driver.crop.addEventListener((_) => seen = driver.crop.value.geometry);
      driver.crop.turn();
      expect(driver.events, [CropEvent$Step(seen)]);
      expect(seen!.quarterTurns, 3);
    });

    test('a restore is none, and drops what goes on', () {
      final driver = CropDriver(CropPolicy.$Android, geometry: half)
        ..drag(_middle, const Offset(50, 0))
        ..crop.restore(null);
      expect(driver.crop.value.geometry, isNull);
      expect(driver.crop.value.isReady, isTrue);
      driver
        ..crop.pointerMove(const CanvasPointer(1, Offset.zero))
        ..up()
        ..crop.turn()
        ..crop.restore(half);
      expect(driver.part, half);
      expect(driver.crop.needsFrames.value, isFalse);
      expect(driver.steps, 1);
    });
  });

  group('another area', () {
    test('ends a gesture as one step and moves the frame at once', () {
      final driver = CropDriver(CropPolicy.$Android, geometry: half)
        ..drag(_middle, const Offset(900, 0))
        ..crop.layout(const Rect.fromLTWH(0, 0, 200, 200));
      expect(driver.steps, 1);
      expect(driver.crop.value.isReady, isTrue);
      expect(driver.scene.frame, const Rect.fromLTWH(0, 25, 200, 150));
      driver.crop.layout(null);
      expect(driver.crop.scene.value, isNull);
    });

    test('ends a turn at its end', () {
      final driver = CropDriver(CropPolicy.$Android)
        ..crop.turn()
        ..pass(50)
        ..crop.layout(const Rect.fromLTWH(0, 0, 200, 200));
      expect(driver.crop.value.isReady, isTrue);
      expect(driver.scene.frame, const Rect.fromLTWH(25, 0, 150, 200));
    });
  });

  test('the frame over a picture can be a fixed frame too', () {
    final driver = CropDriver(
      CropPolicy.$Desktop.copyWith(fixedManner: CropManner.frameOverPicture),
      frame: const CropFrame.locked(ratio: 1),
    );
    expect(driver.scene.handles, hasLength(4));
    driver
      ..drag(driver.scene.frame.bottomRight, const Offset(-100, -100))
      ..up();
    expect(driver.part.size, SourceSize(2000, 2000));
    expect(
      driver.crop.pointerDown(const CanvasPointer(1, Offset.zero)),
      isFalse,
    );
  });
}
