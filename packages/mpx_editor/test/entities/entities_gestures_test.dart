import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'entities_driver.dart';

const _at = Offset(100, 120);
const _android = EntitiesPolicy.$Android;

/// No snapping: the numbers of a gesture alone.
final _free = _android.copyWith(
  snapping: const CanvasSnapping(reach: 0, angleReach: 0, startsHeld: false),
);

void main() {
  final sticker = EntitiesDriver.sticker();
  final other = EntitiesDriver.sticker(id: 'other', at: const Offset(300, 200));

  group('one finger', () {
    test('drags an entity after its slop and selects it: one step', () {
      final driver = EntitiesDriver(_free, entities: [sticker, other])
        ..down(_at)
        ..move(_at + const Offset(16, 0));
      expect(driver.phase, const EntitiesPhase$Idle());
      driver.move(_at + const Offset(36, 0));
      expect(driver.phase, const EntitiesPhase$Moving(EntityGrip.drag));
      expect(driver.state.isReady, isFalse);
      expect(driver.at(), _at + const Offset(20, 0));
      expect(driver.steps, isEmpty);
      driver.up(_at + const Offset(36, 0));

      expect(driver.state.selected, sticker.id);
      expect(driver.state.isReady, isTrue);
      expect(driver.steps, [driver.state.part]);
    });

    test('a drag back to its start is no step', () {
      final driver = EntitiesDriver(_free, entities: [other, sticker])
        ..down(_at)
        ..move(_at + const Offset(60, 0))
        ..move(_at + const Offset(16, 0))
        ..up(_at + const Offset(16, 0));
      expect(driver.steps, isEmpty);
    });

    test('bringing to the front is a step, selecting the front one is not', () {
      final driver = EntitiesDriver(_android, entities: [sticker, other])
        ..tap(const Offset(300, 200));
      expect(driver.steps, isEmpty);
      driver.tap(_at);
      expect(driver.steps.single!.entities, [other, sticker]);
    });

    test('a tap beside the selection deselects, and does nothing else', () {
      final driver = EntitiesDriver(_android, entities: [sticker])..tap(_at);
      expect(driver.down(const Offset(300, 20)), isTrue);
      expect(driver.state.selected, sticker.id);
      driver.up(const Offset(300, 20));
      expect(driver.state.selected, isNull);
      expect(driver.steps, isEmpty);
      expect(driver.down(const Offset(300, 20)), isFalse);
    });

    test('a drag beside the selection deselects, taken to its end', () {
      final driver = EntitiesDriver(_android, entities: [sticker])
        ..tap(_at)
        ..down(const Offset(300, 20))
        ..move(const Offset(200, 20));
      expect(driver.state.selected, isNull);
      driver
        ..move(_at)
        ..up(_at);
      expect(driver.state.selected, isNull);
      expect(driver.at(), _at);
    });

    test('a finger that moved is no long press', () {
      final driver = EntitiesDriver(_free, entities: [sticker])
        ..down(_at)
        ..move(_at + const Offset(30, 0))
        ..pass(1000);
      expect(driver.menu, isNull);
    });

    test('a long press selects, is felt, and its end leaves the menu', () {
      final driver = EntitiesDriver(_android, entities: [sticker])
        ..down(_at)
        ..pass(600)
        ..move(_at + const Offset(80, 0))
        ..up(_at + const Offset(80, 0));
      expect(driver.menu!.entity, sticker.id);
      expect(driver.haptics(EntityHaptic.longPress), 1);
      expect(driver.at(), _at);
      expect(driver.tool.needsFrames.value, isFalse);
    });

    test('a touch closes the menu and does nothing else', () {
      final driver = EntitiesDriver(_android, entities: [sticker, other])
        ..tap(_at)
        ..tap(_at);
      expect(driver.menu, isNotNull);
      driver.tap(const Offset(300, 200));
      expect(driver.menu, isNull);
      expect(driver.state.selected, sticker.id);
    });

    test('a small entity is moved by its middle, not turned', () {
      final small = EntitiesDriver.sticker(scale: 0.1);
      final driver = EntitiesDriver(_free, entities: [small])
        ..tool.select(small.id)
        ..down(_at)
        ..move(_at + const Offset(56, 0));
      expect(driver.phase, const EntitiesPhase$Moving(EntityGrip.drag));
      expect(driver.at(), _at + const Offset(40, 0));
    });

    test('takes the entity in front', () {
      final front = EntitiesDriver.sticker(
        id: 'front',
        at: const Offset(120, 120),
      );
      final driver = EntitiesDriver(_android, entities: [sticker, front])
        ..tap(const Offset(110, 120));
      expect(driver.state.selected, front.id);
    });
  });

  group('two fingers', () {
    test('move, scale and turn the selected one, wherever they are', () {
      final driver = EntitiesDriver(_free, entities: [sticker])
        ..tool.select(sticker.id)
        ..down(const Offset(200, 50));
      expect(driver.down(const Offset(240, 50), id: 2), isTrue);
      driver
        // Twice as far apart, a quarter turn, the middle 10 to the right.
        ..move(const Offset(230, 10))
        ..move(const Offset(230, 90), id: 2);
      expect(driver.phase, const EntitiesPhase$Moving(EntityGrip.pinch));
      final placement = driver.entity().placement;
      expect(placement.scale, closeTo(2, 0.001));
      expect(placement.angle.degrees, closeTo(90, 0.01));
      expect(driver.at(), _at + const Offset(10, 0));

      driver
        ..up(const Offset(230, 10))
        ..move(const Offset(235, 90), id: 2);
      expect(driver.at(), _at + const Offset(15, 0));
      expect(driver.steps, isEmpty);
      driver.up(const Offset(235, 90), id: 2);
      expect(driver.steps, hasLength(1));
    });

    test('move the canvas when nothing is selected', () {
      final driver = EntitiesDriver(_android, entities: [sticker]);
      expect(driver.down(_at), isTrue);
      expect(driver.down(const Offset(200, 50), id: 2), isFalse);
      driver
        ..tool.pointerCancel(1)
        ..pass(1000);
      expect(driver.state.selected, isNull);
      expect(driver.state.phase, const EntitiesPhase$Idle());
    });

    test('turn past half a circle', () {
      final driver = EntitiesDriver(_free, entities: [sticker])
        ..tool.select(sticker.id)
        ..down(const Offset(200, 50))
        ..down(const Offset(240, 50), id: 2);
      for (var degrees = 10; degrees <= 200; degrees += 10) {
        driver.move(
          const Offset(200, 50) +
              Offset.fromDirection(degrees * math.pi / 180, 40),
          id: 2,
        );
      }
      expect(driver.entity().placement.angle.degrees, closeTo(-160, 0.01));
    });

    test('stop at the scale limits, felt once, and come back', () {
      final driver = EntitiesDriver(
        _free.copyWith(maxScale: 3),
        entities: [sticker],
      )..tool.select(sticker.id);
      final box = driver.tool.scene.value!.selection!;
      final arm = box.rightHandle - box.center;
      driver.down(box.rightHandle);
      for (final factor in [2, 4, 6, 2]) {
        driver.move(box.center + arm * factor.toDouble());
        expect(
          driver.entity().placement.scale,
          closeTo(math.min(3, factor), 0.001),
        );
      }
      expect(driver.haptics(EntityHaptic.limit), 1);
      driver.move(box.center + arm / 1000);
      expect(driver.entity().placement.scale, 0.1);
    });

    test('a third one, and a second beside a handle, change nothing', () {
      final driver = EntitiesDriver(_free, entities: [sticker])
        ..tool.select(sticker.id);
      final handle = driver.tool.scene.value!.selection!.rightHandle;
      driver
        ..down(handle)
        ..move(handle + const Offset(20, 0));
      final before = driver.state.part;
      expect(driver.down(_at, id: 2), isTrue);
      driver
        ..move(const Offset(300, 300), id: 2)
        ..up(const Offset(300, 300), id: 2);
      expect(driver.state.part, before);
      expect(driver.phase, const EntitiesPhase$Moving(EntityGrip.handle));
    });

    test('on a trackpad: the selected entity, else the canvas', () {
      final driver = EntitiesDriver(_free, entities: [sticker]);
      expect(driver.tool.startTransform(_at), isFalse);
      driver.tool.select(sticker.id);
      expect(driver.tool.startTransform(_at), isTrue);
      driver.tool
        ..updateTransform(
          pan: const Offset(10, 0),
          scale: 2,
          rotation: math.pi / 2,
        )
        ..updateTransform(scale: double.nan)
        ..endTransform();
      final placement = driver.entity().placement;
      expect(placement.scale, 2);
      expect(placement.angle.degrees, 90);
      expect(driver.at(), _at + const Offset(10, 0));
      expect(driver.steps, hasLength(1));
    });
  });

  group('a cancelled pointer leaves no trace', () {
    test('of a drag', () {
      final driver = EntitiesDriver(_android, entities: [sticker, other])
        ..down(_at)
        ..move(_at + const Offset(90, 50));
      expect(driver.at(), isNot(_at));
      driver.tool.pointerCancel(1);
      expect(driver.entities, [sticker, other]);
      expect(driver.state.selected, isNull);
      expect(driver.state.isReady, isTrue);
      expect(driver.steps, isEmpty);
    });

    test('of a pinch, whose other finger is out of it', () {
      final driver = EntitiesDriver(_android, entities: [sticker])
        ..tool.select(sticker.id)
        ..down(const Offset(200, 50))
        ..down(const Offset(240, 50), id: 2)
        ..move(const Offset(300, 90), id: 2);
      driver.tool.pointerCancel(2);
      driver
        ..move(_at)
        ..up(_at);
      expect(driver.entities, [sticker]);
      expect(driver.steps, isEmpty);
    });
  });

  group('snapping', () {
    test('let go on the way, the entity gets there: one step', () {
      final driver = EntitiesDriver(_android, entities: [sticker])
        ..drag(_at, const Offset(92, 0));
      while (driver.haptics(EntityHaptic.snap) == 0) {
        driver.pass(10);
      }
      driver
        ..pass(50)
        ..up(_at + const Offset(92, 0));
      expect(driver.phase, const EntitiesPhase$Settling());
      expect(driver.state.isReady, isFalse);
      expect(driver.steps, isEmpty);
      driver.pass(150);
      expect(driver.at().dx, 200);
      expect(driver.steps, hasLength(1));
      expect(driver.state.isReady, isTrue);
    });

    test('any input ends that way at once', () {
      final driver = EntitiesDriver(_android, entities: [sticker])
        ..drag(_at, const Offset(92, 0));
      while (driver.haptics(EntityHaptic.snap) == 0) {
        driver.pass(10);
      }
      driver
        ..up(_at + const Offset(92, 0))
        ..tool.flip();
      expect(driver.at().dx, 200);
      expect(driver.steps, hasLength(2));
    });

    test('let go before the wait is over, it stays under the finger', () {
      final driver = EntitiesDriver(_android, entities: [sticker])
        ..drag(_at, const Offset(92, 0))
        ..up(_at + const Offset(92, 0))
        ..pass(1000);
      expect(driver.at().dx, 192);
    });

    test('shows a line while it holds, then fades it', () {
      final driver = EntitiesDriver(_android, entities: [sticker])
        ..drag(_at, const Offset(100, 0))
        ..pass(300);
      expect(driver.tool.scene.value!.guides, [
        const EntityGuideLine(
          EntityGuide.centerX,
          from: Offset(200, 0),
          to: Offset(200, 300),
          opacity: 1,
        ),
      ]);
      driver
        ..up(_at + const Offset(100, 0))
        ..pass(50);
      expect(
        driver.tool.scene.value!.guides.single.opacity,
        closeTo(2 / 3, 0.001),
      );
      driver.pass(150);
      expect(driver.tool.scene.value!.guides, isEmpty);
      expect(driver.tool.needsFrames.value, isFalse);
    });

    test('a fast finger passes the centre where the policy says so', () {
      final driver = EntitiesDriver(EntitiesPolicy.$IOS, entities: [sticker])
        ..down(_at);
      for (var x = 100; x <= 300; x += 5) {
        driver
          ..pass(10)
          ..move(Offset(x.toDouble(), 120));
      }
      expect(driver.haptics(EntityHaptic.snap), 0);
    });
  });

  group('under a turned, mirrored and zoomed picture', () {
    final view = EntitiesDriver.viewOf(
      result: const Rect.fromLTWH(-200, -150, 800, 600),
      degrees: 30,
      mirrored: true,
      scale: 0.2,
    );

    test('an entity goes where the finger goes and turns as it turns', () {
      final driver = EntitiesDriver(_free, view: view);
      driver.tool.add(
        EntityPick.host(
          content: const HostContentKey('a'),
          size: SourceSize(512, 512),
        ),
      );
      final box = driver.tool.scene.value!.selection!;
      driver
        ..down(box.center)
        ..move(box.center + const Offset(56, 0))
        ..up(box.center + const Offset(56, 0));
      final moved = driver.tool.scene.value!.selection!;
      expect(
        moved.center,
        within(distance: 0.01, from: box.center + const Offset(40, 0)),
      );
      driver
        ..down(moved.rightHandle)
        ..move(moved.center + (moved.rightHandle - moved.center).rotated);
      final turned = driver.tool.scene.value!.selection!;
      expect(turned.degrees, closeTo(moved.degrees + 90, 0.01));
      expect(turned.center, within(distance: 0.01, from: moved.center));
    });

    test('a new one is upright, readable and sized by what is in view', () {
      final driver = EntitiesDriver(_android, view: view);
      driver.tool.add(
        EntityPick.host(
          content: const HostContentKey('a'),
          size: SourceSize(512, 256),
        ),
      );
      final box = driver.tool.scene.value!.selection!;
      expect(box.center, within(distance: 0.01, from: const Offset(200, 150)));
      expect(box.degrees.remainder(360), closeTo(0, 0.01));
      expect(box.isMirrored, isFalse);
      // 0.75 of half of the 400 in view.
      expect(box.size.width, closeTo(150, 0.05));
      expect(box.size.height, closeTo(75, 0.05));
      expect(driver.entities.single.placement.mirrored, isTrue);
    });
  });

  test('with Shift a handle only turns, at the angles of the policy as they '
      'are seen', () {
    for (final (policy, turns) in [
      (EntitiesPolicy.$Desktop, true),
      (EntitiesPolicy.$Web, false),
      (_free, false),
    ]) {
      final tilted = EntitiesDriver.sticker(degrees: 10);
      final driver = EntitiesDriver(policy, entities: [tilted])
        ..tool.select(tilted.id);
      final box = driver.tool.scene.value!.selection!;
      Offset to(double degrees, double reach) =>
          box.center + Offset.fromDirection(degrees * math.pi / 180, reach);
      EntityBox now() => driver.tool.scene.value!.selection!;
      final reach = (box.rightHandle - box.center).distance;
      driver
        ..down(box.rightHandle)
        ..move(to(60, reach * 2), shift: true);
      expect(now().degrees, closeTo(turns ? 45 : 60, 0.01));
      expect(now().scale, closeTo(turns ? box.scale : box.scale * 2, 0.01));
      if (!turns) continue;
      driver.move(to(95, reach * 3), shift: true);
      expect(now().degrees, closeTo(90, 0.01));
      // Let go of, the key gives the hand its place back.
      driver.move(to(100, reach * 1.5));
      driver.pass(500);
      expect(now().scale, closeTo(box.scale * 1.5, 0.01));
      driver.up(to(100, reach * 1.5));
      expect(driver.steps, hasLength(1));
    }
  });

  test('the cursor says what is under it', () {
    final driver = EntitiesDriver(EntitiesPolicy.$Desktop, entities: [sticker])
      ..tool.select(sticker.id);
    final box = driver.tool.scene.value!.selection!;
    MouseCursor over(Offset at) =>
        driver.tool.hover(CanvasPointer(0, at, kind: PointerDeviceKind.mouse));
    expect(over(box.center), SystemMouseCursors.move);
    expect(over(box.leftHandle), SystemMouseCursors.grab);
    expect(over(const Offset(390, 10)), MouseCursor.defer);
    expect(driver.tool.hover(null), MouseCursor.defer);
  });

  test('a preset follows what the user points with; a given policy stays', () {
    EntitiesController made([EntitiesPolicy? policy]) => EntitiesController(
      source: EntitiesDriver.picture,
      policy: policy,
      environment: const EditEnvironment(
        platform: EditPlatform.web,
        width: EditWidthClass.wide,
        input: EditInputClass.pointer,
      ),
    )..viewChanged(EntitiesDriver.whole);

    final following = made()..pointerDown(const CanvasPointer(1, _at));
    expect(following.policy.doubleTapEdits, isFalse);
    final given = made(EntitiesPolicy.$Desktop)
      ..pointerDown(const CanvasPointer(1, _at));
    expect(given.policy, EntitiesPolicy.$Desktop);
  });

  test('no order of input breaks it', () {
    for (final policy in [_android, EntitiesPolicy.$IOS]) {
      final random = math.Random(7);
      final driver = EntitiesDriver(
        policy,
        entities: [
          sticker,
          other,
          EntitiesDriver.text(at: const Offset(200, 60)),
        ],
      );
      final tool = driver.tool;
      Offset place() =>
          Offset(random.nextDouble() * 400, random.nextDouble() * 300);
      final down = <int>{};
      for (var i = 0; i < 4000; i++) {
        final id = random.nextInt(3) + 1;
        switch (random.nextInt(19)) {
          case < 4:
            if (!down.contains(id) &&
                driver.down(place(), id: id, isSecondary: id == 3)) {
              down.add(id);
            }
          case < 9:
            if (down.contains(id)) driver.move(place(), id: id);
          case < 12:
            if (down.remove(id)) driver.up(place(), id: id);
          case 12:
            if (down.remove(id)) tool.pointerCancel(id);
          case 13:
            driver.pass(random.nextInt(60) * 10);
          case 14:
            tool.viewChanged(
              random.nextInt(4) == 0
                  ? null
                  : EntitiesDriver.viewOf(degrees: random.nextInt(9) * 10),
            );
          case 15:
            tool
              ..duplicate()
              ..flip();
          case 16:
            random.nextBool() ? tool.addText() : tool.editText('Text');
          case 17:
            random.nextBool() ? tool.remove() : tool.back();
          case 18:
            tool
              ..startEdit()
              ..nextStyle();
        }
        final state = driver.state;
        if (state.selected != null) expect(tool.selected, isNotNull);
        if (state.isReady && state.phase is! EntitiesPhase$Editing) {
          // Whatever is there now, the history knows.
          expect(
            state.part,
            driver.steps.isEmpty ? isNotNull : equals(driver.steps.last),
          );
        }
      }
      expect(driver.steps, isNotEmpty);
      driver.events.clear();
    }
  });
}

extension on Offset {
  /// A quarter turn clockwise on screen.
  Offset get rotated => Offset(-dy, dx);
}
