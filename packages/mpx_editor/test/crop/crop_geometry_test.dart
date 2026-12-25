import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'crop_driver.dart';

const _presets = {
  'android': (CropPolicy.$Android, CropMotion.$Android),
  'iOS': (CropPolicy.$IOS, CropMotion.$IOS),
  'desktop': (CropPolicy.$Desktop, CropMotion.$Desktop),
  'web': (CropPolicy.$Web, CropMotion.$Web),
};

Offset _rotate(Offset point, double degrees) {
  final radians = degrees * math.pi / 180;
  return Offset(
    point.dx * math.cos(radians) - point.dy * math.sin(radians),
    point.dx * math.sin(radians) + point.dy * math.cos(radians),
  );
}

/// Where [point] is in the result of [part], from its centre, by the order
/// the part documents: free turn, cut, flip, quarter turns.
Offset _inResult(GeometryPart part, Offset point) {
  final turned = _rotate(
    point - Offset(part.center.x, part.center.y),
    part.angle.degrees,
  );
  final flipped = part.mirrored ? Offset(-turned.dx, turned.dy) : turned;
  return _rotate(flipped, part.quarterTurns * 90);
}

Size _shown(GeometryPart part) {
  final size = Size(part.size.width, part.size.height);
  return part.quarterTurns.isOdd ? size.flipped : size;
}

void _expectCovered(GeometryPart part, MediaDimensions source) {
  final (w, h) = (part.size.width / 2, part.size.height / 2);
  for (final corner in [Offset(w, h), Offset(-w, h)]) {
    for (final sign in [1.0, -1.0]) {
      final point =
          Offset(part.center.x, part.center.y) +
          _rotate(corner * sign, -part.angle.degrees);
      expect(point.dx, inInclusiveRange(-0.1, source.width + 0.1));
      expect(point.dy, inInclusiveRange(-0.1, source.height + 0.1));
    }
  }
}

/// The scene shows [part]: its rectangle on the frame, every point where the
/// result has it.
void _expectShows(CropScene scene, GeometryPart part) {
  final scale = scene.frame.width / _shown(part).width;
  for (final point in const [Offset.zero, Offset(4000, 0), Offset(700, 900)]) {
    final seen = scene.toCanvas(SourcePoint(point.dx, point.dy));
    final expected = scene.frame.center + _inResult(part, point) * scale;
    expect((seen - expected).distance, lessThan(0.01 + 0.03 * scale));
  }
}

void main() {
  for (final MapEntry(key: name, value: (policy, motion)) in _presets.entries) {
    for (final frame in const [
      CropFrame.free(),
      CropFrame.locked(ratio: 1),
      CropFrame.locked(ratio: 3),
    ]) {
      test('any commands leave a covered crop that is shown as it is kept: '
          '$name, $frame', () {
        final random = math.Random(7);
        final driver = CropDriver(
          policy,
          motion: motion,
          frame: frame,
          hasWheel: true,
          suggestedAngle: EditAngle.degrees(7),
        );
        final crop = driver.crop;
        Offset place() =>
            Offset(random.nextDouble() * 400, random.nextDouble() * 400);
        Offset way() => place() - const Offset(200, 200);

        for (var i = 0; i < 400; i++) {
          switch (random.nextInt(10)) {
            case 0:
              crop.turn();
            case 1:
              crop.mirror();
            case 2:
              final ratios = crop.ratios;
              if (ratios.isNotEmpty) {
                crop.setRatio(ratios[random.nextInt(ratios.length)]);
              }
            case 3:
              if (random.nextInt(4) == 0) crop.reset();
            case 4:
              driver.wheel(random.nextDouble() * 120 - 60);
            case 5:
              driver.pinch(math.exp(random.nextDouble() * 4 - 2));
              crop.pointerMove(CanvasPointer(2, place()));
              _expectCovered(driver.part, crop.source);
              driver.liftBoth();
            case 6:
              crop.scroll(Offset.zero, Offset(0, way().dx));
            case 7:
              driver.drag(driver.scene.frame.bottomRight, way());
              _expectCovered(driver.part, crop.source);
              driver.up();
            default:
              driver.drag(place(), way());
              _expectCovered(driver.part, crop.source);
              driver.up();
          }
          if (random.nextBool()) driver.pass(random.nextInt(400));

          _expectCovered(driver.part, crop.source);
          expect(driver.part.fittedTo(crop.source), driver.part);
          expect(crop.value.geometry?.isIdentityOn(crop.source), isNot(true));
          if (frame.ratio case final ratio?) {
            final shown = _shown(driver.part);
            expect(shown.width / shown.height, closeTo(ratio, ratio * 0.01));
          }
          if (crop.value.isReady) _expectShows(driver.scene, driver.part);
        }
      });
    }
  }

  group('a movement starts where the picture is and ends at the crop:', () {
    final start = CropDriver.half.copyWith(
      center: SourcePoint(1800, 1400),
      angle: EditAngle.degrees(8),
      quarterTurns: 1,
      mirrored: true,
    );
    final commands = <String, void Function(CropController)>{
      'turn': (crop) => crop.turn(),
      'mirror': (crop) => crop.mirror(),
      'ratio': (crop) => crop.setRatio(const CropRatio.of(16, 9)),
      'reset': (crop) => crop.reset(),
    };
    for (final MapEntry(key: name, value: command) in commands.entries) {
      test(name, () {
        for (final (policy, _) in _presets.values) {
          final driver = CropDriver(
            policy,
            motion: CropMotion.$Web,
            geometry: start,
          );
          final before = driver.scene;
          command(driver.crop);
          expect(driver.phase, isA<CropPhase$Settling>());

          for (final point in [SourcePoint(0, 0), SourcePoint(4000, 700)]) {
            expect(
              (driver.scene.toCanvas(point) - before.toCanvas(point)).distance,
              lessThan(0.01),
            );
          }
          expect(
            (driver.scene.frame.topLeft - before.frame.topLeft).distance,
            lessThan(0.01),
          );

          final kept = driver.part;
          driver.settle();
          expect(driver.part, kept, reason: 'the state was at the end');
          _expectShows(driver.scene, kept);
        }
      });
    }
  });

  test('a turn back moves the picture counter-clockwise, halfway at 45', () {
    final driver = CropDriver(
      CropPolicy.$Web,
      motion: const CropMotion(turn: CropTiming.curve(Duration(seconds: 1))),
    )..crop.turn();
    double tilt() {
      final scene = driver.scene;
      final side =
          scene.toCanvas(SourcePoint(4000, 0)) -
          scene.toCanvas(SourcePoint(0, 0));
      return side.direction * 180 / math.pi;
    }

    driver.pass(500);
    expect(tilt(), closeTo(-45, 1));
    driver.settle();
    expect(tilt(), closeTo(-90, 0.01));
  });

  test('a flip is across the screen, however the crop is turned', () {
    final driver = CropDriver(
      CropPolicy.$IOS,
      geometry: CropDriver.half.copyWith(quarterTurns: 1),
    );
    final before = driver.scene.toCanvas(SourcePoint(2300, 1100));
    driver
      ..crop.mirror()
      ..settle();
    final after = driver.scene.toCanvas(SourcePoint(2300, 1100));

    expect(after.dx, closeTo(400 - before.dx, 0.01));
    expect(after.dy, closeTo(before.dy, 0.01));
  });

  group('the wheel', () {
    test('turned back gives the crop back, over many drags', () {
      final driver = CropDriver(CropPolicy.$IOS)..wheel(30);
      expect(driver.part.size.width, lessThan(3000));
      driver
        ..wheel(-12)
        ..wheel(-18);

      expect(driver.crop.value.angle.degrees, closeTo(0, 0.001));
      expect(driver.part.size.width, closeTo(4000, 1));
    });

    test('keeps the crop at its place while it covers', () {
      final driver = CropDriver(
        CropPolicy.$Android,
        geometry: CropDriver.half.copyWith(size: SourceSize(400, 300)),
      )..wheel(20);

      expect(driver.part.center, SourcePoint(2000, 1500));
      expect(driver.part.size, SourceSize(400, 300));
    });

    test('left at a right angle becomes a quarter turn', () {
      for (final mirrored in [false, true]) {
        final driver = CropDriver(
          CropPolicy.$Web,
          geometry: CropDriver.half.copyWith(mirrored: mirrored),
        );
        driver.crop
          ..startWheel()
          ..moveWheel(-1000);
        final before = driver.scene.toCanvas(SourcePoint(2100, 1500));
        expect(driver.part.angle.degrees, 90);
        driver.crop.endWheel();

        expect(driver.part.angle, EditAngle.zero);
        expect(driver.part.quarterTurns, mirrored ? 3 : 1);
        final after = driver.scene.toCanvas(SourcePoint(2100, 1500));
        expect((after - before).distance, lessThan(0.1));
      }
    });

    test('held near 0 rests there, then follows the finger again', () {
      final driver = CropDriver(CropPolicy.$Web)..crop.startWheel();
      final pixel = driver.crop.policy.wheel.degreesPerPixel;
      driver.crop
        ..moveWheel(-20 / pixel)
        ..moveWheel(15 / pixel);
      expect(driver.scene.angle, closeTo(5, 0.01));
      driver.pass(420);
      expect(driver.scene.angle, 0);
      driver.pass(700);
      expect(driver.scene.angle, 0);
      driver.pass(300);
      expect(driver.scene.angle, closeTo(5, 0.01));
      expect(driver.crop.needsFrames.value, isFalse);
    });

    test('slow from 0 is not held back', () {
      final driver = CropDriver(CropPolicy.$Web)..crop.startWheel();
      driver.crop.moveWheel(-10);
      driver.pass(500);
      expect(driver.scene.angle, closeTo(3.57, 0.01));
    });

    test('an angle past the range opens as it is and can come back', () {
      final driver = CropDriver(
        CropPolicy.$Android,
        geometry: CropDriver.half.copyWith(angle: EditAngle.degrees(60)),
      );
      expect(driver.crop.value.angle.degrees, 60);
      driver.wheel(-20);
      expect(driver.crop.value.angle.degrees, closeTo(40, 0.01));
    });

    test('set without a drag stays in its range', () {
      final driver = CropDriver(CropPolicy.$Android)
        ..crop.setAngle(EditAngle.degrees(80));
      expect(driver.crop.value.angle.degrees, 45);
      expect(driver.steps, 1);
    });

    test('feels its ends once', () {
      final driver = CropDriver(CropPolicy.$Android)..crop.startWheel();
      driver.crop
        ..moveWheel(-1000)
        ..moveWheel(-10)
        ..moveWheel(-10);
      expect(driver.events, [const CropEvent$Notch(isEnd: true)]);
    });
  });

  group('a ratio', () {
    GeometryPart picked(CropPolicy policy, {GeometryPart? from}) =>
        (CropDriver(policy, geometry: from ?? CropDriver.half)
              ..crop.setRatio(const CropRatio.of(1, 1))
              ..settle())
            .part;

    test('is taken as the policy says', () {
      expect(picked(CropPolicy.$Android).size, SourceSize(1500, 1500));
      expect(picked(CropPolicy.$IOS).size, SourceSize(2000, 2000));
      expect(picked(CropPolicy.$Desktop).size, SourceSize(3000, 3000));
      final aside = CropDriver.half.copyWith(center: SourcePoint(1000, 1500));
      expect(
        picked(CropPolicy.$Desktop, from: aside).center,
        SourcePoint(1500, 1500),
        reason: 'as near to the crop as the picture lets it',
      );
      expect(
        picked(CropPolicy.$Web, from: aside).center,
        SourcePoint(2000, 1500),
      );
    });

    test('is kept in the recipe as it was before the turns', () {
      final driver = CropDriver(
        CropPolicy.$IOS,
        geometry: CropDriver.half.copyWith(quarterTurns: 1),
      )..crop.setRatio(const CropRatio.of(2, 3));

      expect(driver.crop.value.ratio, EditRatio(2, 3));
      expect(driver.part.ratio, EditRatio(3, 2));

      final again = CropDriver(CropPolicy.$IOS, geometry: driver.part);
      expect(again.crop.value.ratio, EditRatio(2, 3));
      expect(again.crop.isLockedTo(const CropRatio.of(2, 3)), isTrue);
      expect(again.crop.isLockedTo(const CropRatio.of(1, 1)), isFalse);
    });

    test('of the picture itself stands with it', () {
      final driver = CropDriver(CropPolicy.$IOS)
        ..crop.turn()
        ..settle()
        ..crop.setRatio(const CropRatio.original());

      expect(driver.crop.value.ratio, EditRatio(3, 4));
    });

    test('holds under every handle', () {
      for (final handle in CropHandle.values) {
        final driver =
            CropDriver(CropPolicy.$Android, geometry: CropDriver.half)
              ..crop.setRatio(const CropRatio.of(1, 1))
              ..settle();
        final from = driver.scene.handles[handle]!.center;
        driver.drag(from, Offset(-handle.x * 90, -handle.y * 90));

        expect(driver.phase, CropPhase$Resizing(handle));
        final frame = driver.scene.frame;
        expect(frame.width, closeTo(310, 0.5), reason: handle.name);
        expect(frame.height, closeTo(310, 0.5), reason: handle.name);
      }
    });
  });

  group('a fixed frame', () {
    test('cuts the largest crop of its ratio from the start', () {
      final driver = CropDriver(
        CropPolicy.$Android,
        frame: const CropFrame.locked(ratio: 1),
      );
      expect(driver.part.size, SourceSize(3000, 3000));
      expect(driver.steps, 0);
      expect(driver.crop.value.reset, CropReset.none);
    });

    test('cuts a crop of another ratio down', () {
      final driver = CropDriver(
        CropPolicy.$Android,
        geometry: CropDriver.half,
        frame: const CropFrame.locked(ratio: 1),
      );
      expect(driver.part.size, SourceSize(1500, 1500));
      expect(driver.part.center, SourcePoint(2000, 1500));
    });

    test('keeps its ratio through turns, and four of them give it back', () {
      final driver = CropDriver(
        CropPolicy.$IOS,
        frame: const CropFrame.locked(ratio: 2),
      );
      final start = driver.part;
      driver
        ..crop.turn()
        ..settle();
      expect(driver.part.size, SourceSize(1500, 3000));
      expect(driver.scene.frame.size, const Size(400, 200));
      for (var i = 0; i < 3; i++) {
        driver
          ..crop.turn()
          ..settle();
      }
      expect(driver.part, start);
    });

    test('takes no ratio', () {
      final driver = CropDriver(
        CropPolicy.$Web,
        frame: const CropFrame.locked(ratio: 1),
      );
      final before = driver.part;
      driver.crop.setRatio(const CropRatio.of(3, 2));
      expect(driver.crop.ratios, isEmpty);
      expect(driver.part, before);
    });
  });

  test('the suggested angle is one step, and then a reset is offered', () {
    final driver = CropDriver(
      CropPolicy.$IOS,
      suggestedAngle: EditAngle.degrees(-4),
    )..crop.reset();
    expect(driver.crop.value.angle.degrees, -4);
    expect(driver.crop.value.reset, CropReset.reset);
    driver
      ..settle()
      ..crop.reset()
      ..settle();
    expect(driver.crop.value.geometry, isNull);
    expect(driver.steps, 2);
  });

  test('without a canvas every command is there at once', () {
    final driver = CropDriver(CropPolicy.$Android, isShown: false);
    driver.crop
      ..turn()
      ..mirror()
      ..setRatio(const CropRatio.of(1, 1));

    expect(driver.crop.scene.value, isNull);
    expect(driver.crop.needsFrames.value, isFalse);
    expect(driver.crop.value.isReady, isTrue);
    expect(driver.part.quarterTurns, 1);
    expect(driver.part.mirrored, isTrue);
    expect(driver.part.size, SourceSize(3000, 3000));
    expect(driver.steps, 3);
  });
}
