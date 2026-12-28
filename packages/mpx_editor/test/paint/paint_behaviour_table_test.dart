import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'paint_driver.dart';

/// The platforms of the behaviour table, a column each.
enum _On {
  android(PaintPolicy.$Android),
  iOS(PaintPolicy.$IOS),
  desktop(PaintPolicy.$Desktop),
  web(PaintPolicy.$Web);

  const _On(this.policy);

  final PaintPolicy policy;
}

/// One row: what a trigger gives on each platform.
void _row<T>(
  String trigger, {
  required T android,
  required T iOS,
  required T desktop,
  required T web,
  required Object? Function(PaintDriver driver) read,
}) {
  final expected = {
    _On.android: android,
    _On.iOS: iOS,
    _On.desktop: desktop,
    _On.web: web,
  };
  for (final MapEntry(key: platform, :value) in expected.entries) {
    test('$trigger: ${platform.name}', () {
      expect(read(PaintDriver(platform.policy)), value);
    });
  }
}

void main() {
  _row(
    'a tap on a shape that was let go of',
    android: 'a dot',
    iOS: 'selects it',
    desktop: 'selects it',
    web: 'selects it',
    read: (driver) {
      driver
        ..paint.addShape(PaintShapeKind.rectangle)
        ..tap(const Offset(20, 20))
        ..tap(const Offset(200, 200));
      return switch (driver.items) {
        [PaintShape()] when driver.paint.value.shape != null => 'selects it',
        [PaintShape(), PaintItem$Stroke()] => 'a dot',
        _ => driver.items,
      };
    },
  );

  _row(
    'the pen from thinnest to thickest, on screen, over a result 400 x 200',
    android: [closeTo(2.4, 0.1), closeTo(19.1, 0.1)],
    iOS: [closeTo(0.8, 0.1), closeTo(28, 0.1)],
    desktop: [closeTo(3.4, 0.1), closeTo(25, 0.1)],
    web: [closeTo(2, 0.1), closeTo(32, 0.1)],
    read: (driver) => [
      for (final size in const [0.0, 1.0])
        () {
          driver
            ..paint.setSize(size)
            ..tap(const Offset(100, 200));
          return driver.onScreen(driver.stroke.size);
        }(),
    ],
  );

  _row(
    'the eraser, the same',
    android: [closeTo(8.6, 0.1), closeTo(32.3, 0.1)],
    iOS: [closeTo(0.8, 0.1), closeTo(28, 0.1)],
    desktop: [closeTo(3.4, 0.1), closeTo(25, 0.1)],
    web: [closeTo(2, 0.1), closeTo(32, 0.1)],
    read: (driver) {
      driver
        ..tap(const Offset(100, 200))
        ..paint.setBrush(PaintBrush.eraser);
      return [
        for (final size in const [0.0, 1.0])
          () {
            driver
              ..paint.setSize(size)
              ..tap(const Offset(100, 200));
            return driver.onScreen(driver.stroke.size);
          }(),
      ];
    },
  );

  _row(
    'a pen drawn fast against one drawn slowly',
    android: 'wider',
    iOS: 'thinner',
    desktop: 'even',
    web: 'even',
    read: (driver) {
      // Three pixels in 8 ms is slow, thirty is fast.
      double last(double way) {
        driver.down(const Offset(0, 200));
        for (var i = 1; i <= 13; i++) {
          driver.move(Offset(i * way, 200));
        }
        final width = driver.stroke.path.points.last.width;
        driver.up();
        return width;
      }

      final slow = last(3);
      final fast = last(30);
      return switch (fast - slow) {
        > 0.05 => 'wider',
        < -0.05 => 'thinner',
        _ => 'even',
      };
    },
  );

  _row(
    'how far a finger goes before a dot becomes a line',
    android: 5,
    iOS: 2,
    desktop: 2,
    web: 12,
    read: (driver) {
      driver
        ..paint.setSize(1)
        ..down(const Offset(100, 200));
      var way = 0;
      while (driver.items.isEmpty && way < 50) {
        way++;
        driver.move(Offset(100.0 + way, 200));
      }
      return way;
    },
  );

  _row(
    'a finger beside a shape still holds it, in logical pixels',
    android: 30,
    iOS: 14,
    desktop: 4,
    web: 4,
    read: (driver) {
      driver.paint
        ..setSize(0)
        ..addShape(PaintShapeKind.arrow);
      // Away from its handles, to the right of the line's edge.
      final handles = driver.paint.handles.value;
      final place = Offset.lerp(
        handles[PaintHandle.tail],
        handles[PaintHandle.middle],
        0.5,
      )!;
      final edge = driver.onScreen(driver.paint.value.shape!.thickness) / 2;
      // Handles reach further than the shape does on some platforms.
      driver.paint.policy = driver.paint.policy.copyWith(handleReach: 1);
      var way = 0;
      while (way < 60) {
        driver.down(place + Offset(edge + way + 0.9, 0));
        final isHeld = driver.paint.value.phase is PaintPhase$Reshaping;
        driver.up();
        if (!isHeld) break;
        way++;
      }
      return way;
    },
  );

  _row(
    'the most strokes and shapes',
    android: 1000,
    iOS: 500,
    desktop: 1000,
    web: 1000,
    read: (driver) => driver.paint.policy.maxItems,
  );

  test('a browser gives a finger larger places to touch than a mouse', () {
    PaintPolicy on(EditInputClass input) => PaintPolicy.forEnvironment(
      EditEnvironment(
        platform: EditPlatform.web,
        width: EditWidthClass.wide,
        input: input,
      ),
    );

    expect(on(EditInputClass.pointer), PaintPolicy.$Web);
    expect(on(EditInputClass.touch).handleReach, 24);

    // And the preset follows what is used; one the host set does not.
    PaintController create([PaintPolicy? policy]) =>
        PaintController(
            source: PaintDriver.picture,
            policy: policy,
            environment: const EditEnvironment(
              platform: EditPlatform.web,
              width: EditWidthClass.wide,
              input: EditInputClass.pointer,
            ),
          )
          ..viewChanged(PaintDriver.view())
          ..pointerDown(const CanvasPointer(1, Offset(100, 200)))
          ..pointerCancel(1);
    expect(create().policy.handleReach, 24);
    expect(create(PaintPolicy.$Web).policy.handleReach, 10);
  });

  _row(
    'a finger that rests for 0.6 s, held or lifted then',
    android: ('all', 'all'),
    iOS: ('all', 'nothing'),
    desktop: ('a dot', 'a dot'),
    web: ('a dot', 'a dot'),
    read: (driver) {
      String what() => switch (driver.items) {
        [] => 'nothing',
        // From the middle to a corner, twice.
        [PaintItem$Stroke(:final size)] when size > 4470 => 'all',
        [PaintItem$Stroke(:final path)] when path.points.length == 1 => 'a dot',
        _ => '${driver.items}',
      };
      String rest({required int lifted}) {
        driver.down(const Offset(200, 200));
        driver.wait(lifted);
        driver.up(const Offset(200, 200));
        driver.wait(1500 - lifted);
        final result = what();
        driver.paint.restore(null);
        return result;
      }

      return (rest(lifted: 1400), rest(lifted: 600));
    },
  );

  _row(
    'a pause at the end of a circle',
    android: 'an ellipse',
    iOS: 'the stroke',
    desktop: 'the stroke',
    web: 'the stroke',
    read: (driver) {
      driver
        ..follow(PaintDrawings.circle)
        ..wait(400)
        ..up(PaintDrawings.circle.last)
        ..wait(1000);
      return switch (driver.items) {
        [PaintShape$Figure(kind: FigureKind.ellipse)] => 'an ellipse',
        [PaintItem$Stroke()] => 'the stroke',
        _ => '${driver.items}',
      };
    },
  );

  _row(
    'Shift while a stroke is drawn',
    android: 'by hand',
    iOS: 'by hand',
    desktop: 'by hand',
    web: 'straight',
    read: (driver) {
      driver.down(const Offset(100, 150));
      for (var i = 1; i <= 10; i++) {
        driver.move(Offset(100.0 + i * 10, 150.0 + i * i / 4), shift: true);
      }
      driver.up();
      final points = driver.stroke.path.points;
      return points.length == 2 && points.last.y == points.first.y
          ? 'straight'
          : 'by hand';
    },
  );

  _row(
    'a shape let go of three pixels off the middle',
    android: 'free',
    iOS: 'snapped',
    desktop: 'free',
    web: 'free',
    read: (driver) {
      driver
        ..paint.addShape(PaintShapeKind.ellipse)
        ..down(const Offset(200, 200));
      // Away and slowly back.
      for (var i = 1; i <= 40; i++) {
        driver
          ..move(Offset(200.0 + i, 200))
          ..wait(20);
      }
      for (var i = 40; i >= 3; i--) {
        driver
          ..move(Offset(200.0 + i, 200))
          ..wait(20);
      }
      driver.up(const Offset(203, 200));
      final center = (driver.items.single as PaintShape$Figure).box.center;
      return center.x == 2000 ? 'snapped' : 'free';
    },
  );

  _row(
    'how far off the copy of a shape 80 x 80 lies on screen',
    android: null,
    iOS: const Offset(40, 40),
    desktop: const Offset(26.67, 26.67),
    web: const Offset(26.67, 26.67),
    read: (driver) {
      driver.paint
        ..addShape(PaintShapeKind.rectangle)
        ..duplicateShape();
      if (driver.items.length == 1) return null;
      final [first as PaintShape$Figure, second as PaintShape$Figure] =
          driver.items;
      double off(double from, double to) =>
          ((to - from) * 10).roundToDouble() / 100;
      return Offset(
        off(first.box.center.x, second.box.center.x),
        off(first.box.center.y, second.box.center.y),
      );
    },
  );

  _row(
    'a shape that is chosen',
    android: 'is there',
    iOS: 'is there',
    desktop: 'waits to be drawn',
    web: 'waits to be drawn',
    read: (driver) {
      driver.paint.chooseShape(PaintShapeKind.star);
      return switch (driver.paint.value) {
        PaintState(shape: PaintShape(), armed: null) => 'is there',
        PaintState(paint: null, armed: PaintShapeKind.star) =>
          'waits to be drawn',
        final state => '$state',
      };
    },
  );

  _row(
    'how long an arrow\'s head takes, in milliseconds',
    android: 240,
    iOS: 200,
    desktop: 0,
    web: 120,
    read: (driver) {
      driver
        ..paint.setBrush(PaintBrush.arrow)
        ..draw(const Offset(100, 150), const Offset(200, 150));
      var passed = 0;
      while (!driver.paint.value.isReady && passed < 1000) {
        driver.wait(10);
        passed += 10;
      }
      return passed;
    },
  );

  test('a browser puts a chosen shape in the middle for a finger', () {
    expect(
      PaintPolicy.forEnvironment(
        const EditEnvironment(
          platform: EditPlatform.web,
          width: EditWidthClass.wide,
          input: EditInputClass.touch,
        ),
      ).drawsShapes,
      isFalse,
    );
  });

  test('a policy can be taken away what it has', () {
    final policy = PaintPolicy.$Android.copyWith(
      fill: () => null,
      recognition: () => null,
    );
    expect(policy.fill, isNull);
    expect(policy.recognition, isNull);
    expect(policy.copyWith(step: 3).fill, isNull);
    expect(policy, isNot(PaintPolicy.$Android));
    expect(PaintPolicy.$IOS.copyWith(snapping: () => null).snapping, isNull);
    expect(PaintPolicy.$IOS.copyWith(duplicate: () => null).duplicate, isNull);
  });

  test('every brush has a size in every preset, and the blur brush is there '
      'for a photo only', () {
    const drawn = [
      PaintBrush.pen,
      PaintBrush.arrow,
      PaintBrush.marker,
      PaintBrush.neon,
      PaintBrush.eraser,
    ];
    for (final kind in EditSourceKind.values) {
      expect(PaintController.brushesFor(kind), [
        ...drawn,
        if (kind == EditSourceKind.photo) PaintBrush.blur,
      ]);
    }
    for (final platform in _On.values) {
      for (final brush in PaintBrush.values) {
        final sizes = platform.policy.sizesOf(brush);
        expect(sizes.min, greaterThan(0));
        expect(sizes.max, greaterThan(sizes.min));
      }
    }
  });
}
