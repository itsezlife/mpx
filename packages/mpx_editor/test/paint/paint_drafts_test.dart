import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'paint_driver.dart';

/// Shapes drawn, copied and snapped; straight lines.
void main() {
  late PaintDriver driver;
  late PaintController paint;

  void on(PaintPolicy policy) {
    driver = PaintDriver(policy);
    paint = driver.paint;
  }

  group('a chosen shape', () {
    setUp(() => on(PaintPolicy.$Desktop));

    PaintShape$Figure figure() => driver.items.last as PaintShape$Figure;

    test('is drawn from corner to corner, selected, and the next touch does '
        'not draw another', () {
      paint.chooseShape(PaintShapeKind.rectangle);
      expect(paint.hover(null), MouseCursor.defer);
      driver.drag(const Offset(100, 150), const Offset(180, 200));
      expect(paint.value.phase, const PaintPhase$Drawing());
      expect(driver.items, hasLength(1));
      driver.up(const Offset(180, 200));

      final box = figure().box;
      expect((box.center.x, box.center.y), (1400, 750));
      expect((box.radiusX, box.radiusY), (400, 250));
      expect(paint.value.shape, figure());
      expect(paint.value.armed, isNull);
      expect(driver.steps, 1);

      driver.draw(const Offset(300, 250), const Offset(350, 280));
      expect(driver.items, hasLength(1));
    });

    test('is drawn towards any corner alike', () {
      for (final (from, to) in const [
        (Offset(180, 200), Offset(100, 150)),
        (Offset(100, 200), Offset(180, 150)),
      ]) {
        on(PaintPolicy.$Desktop);
        paint.chooseShape(PaintShapeKind.ellipse);
        driver.draw(from, to);
        expect((figure().box.center.x, figure().box.center.y), (1400, 750));
      }
    });

    test('is as large as usual where a click is', () {
      paint.chooseShape(PaintShapeKind.ellipse);
      driver
        ..down(const Offset(100, 150))
        ..move(const Offset(102, 151))
        ..up(const Offset(102, 151));

      final box = figure().box;
      expect((box.center.x, box.center.y), (1000, 500));
      // Two fifths of the result across.
      expect(box.radiusX, 400);
    });

    test('too small it is seen through, and nothing when let go of; the next '
        'touch tries again', () {
      paint.chooseShape(PaintShapeKind.rectangle);
      driver.drag(const Offset(100, 150), const Offset(115, 165));
      expect(figure().color.argb >>> 24, closeTo(128, 1));
      driver.up(const Offset(115, 165));
      expect(driver.items, isEmpty);
      expect(driver.steps, 0);
      expect(paint.value.armed, PaintShapeKind.rectangle);

      driver.draw(const Offset(100, 150), const Offset(180, 200));
      expect(figure().color.argb >>> 24, 255);
    });

    test('an arrow goes from where it began to where it ends; Shift keeps it '
        'to 45 degrees and a shape as wide as high', () {
      paint.chooseShape(PaintShapeKind.arrow);
      driver.draw(const Offset(100, 200), const Offset(180, 230));
      final arrow = driver.items.last as PaintShape$Arrow;
      expect((arrow.tail.x, arrow.tail.y), (1000, 1000));
      expect((arrow.tip.x, arrow.tip.y), (1800, 1300));

      paint.chooseShape(PaintShapeKind.arrow);
      driver
        ..down(const Offset(100, 200))
        ..move(const Offset(180, 210), shift: true)
        ..up(const Offset(180, 210));
      expect((driver.items.last as PaintShape$Arrow).tip.y, 1000);

      paint.chooseShape(PaintShapeKind.ellipse);
      driver
        ..down(const Offset(100, 200))
        ..move(const Offset(160, 220), shift: true)
        ..up(const Offset(160, 220));
      expect((figure().box.radiusX, figure().box.radiusY), (300, 300));
    });

    test('is upright for who sees the picture turned', () {
      paint
        ..viewChanged(PaintDriver.view(degrees: 90))
        ..chooseShape(PaintShapeKind.rectangle);
      driver.draw(const Offset(170, 160), const Offset(230, 180));

      expect(figure().box.angle.degrees, closeTo(-90, 0.01));
      expect(figure().box.radiusX, closeTo(300, 0.1));
      expect(figure().box.radiusY, closeTo(100, 0.1));
    });

    test('takes the colour and the size set while it waits', () {
      const blue = EditColor(0xFF0A84FF);
      paint
        ..chooseShape(PaintShapeKind.rectangle)
        ..setColor(blue)
        ..setSize(1);
      driver.draw(const Offset(100, 150), const Offset(180, 200));

      expect(figure().color, blue);
      expect(driver.onScreen(figure().thickness), closeTo(25, 0.1));
    });

    test('is let go of by a key, the other button or a brush; the other '
        'button takes back one that is drawn, and it stays chosen', () {
      paint.chooseShape(PaintShapeKind.star);
      expect(paint.disarmShape(), isTrue);
      expect(paint.disarmShape(), isFalse);

      paint.chooseShape(PaintShapeKind.star);
      expect(driver.down(const Offset(100, 150), secondary: true), isTrue);
      driver.up(const Offset(100, 150));
      expect(paint.value.armed, isNull);
      expect(driver.down(const Offset(100, 150), secondary: true), isFalse);

      paint
        ..chooseShape(PaintShapeKind.star)
        ..setBrush(PaintBrush.marker);
      expect(paint.value.armed, isNull);

      paint.chooseShape(PaintShapeKind.star);
      driver
        ..drag(const Offset(100, 150), const Offset(180, 200))
        ..move(const Offset(180, 200), secondary: true);
      expect(driver.items, isEmpty);
      driver
        ..move(const Offset(190, 210))
        ..up(const Offset(190, 210));
      expect(driver.items, isEmpty);
      expect(paint.value.armed, PaintShapeKind.star);
      expect(driver.steps, 0);
    });

    test('chosen at once it is put in the middle', () {
      paint.chooseShape(PaintShapeKind.star, atOnce: true);

      expect(paint.value.armed, isNull);
      expect(figure().box.center.x, 2000);
    });

    test('a burst of choices is one shape', () {
      PaintShapeKind.values.forEach(paint.chooseShape);
      expect(paint.value.armed, PaintShapeKind.values.last);
      driver
        ..tap(const Offset(200, 200))
        ..tap(const Offset(200, 200));
      expect(driver.items, hasLength(1));

      on(PaintPolicy.$Android);
      PaintShapeKind.values.forEach(paint.chooseShape);
      expect(driver.items, hasLength(1));
    });

    test('without room it is told', () {
      on(PaintPolicy.$Desktop.copyWith(maxItems: 1));
      driver.tap(const Offset(100, 150));
      driver.events.clear();
      paint.chooseShape(PaintShapeKind.star);
      driver.draw(const Offset(100, 150), const Offset(180, 200));

      expect(driver.events, const [PaintEvent$Full()]);
      expect(driver.items, hasLength(1));
    });
  });

  group('a copy', () {
    setUp(() => on(PaintPolicy.$Desktop));

    test('lies on top, is selected and is one step', () {
      paint.addShape(PaintShapeKind.bubble);
      driver.events.clear();
      paint.duplicateShape();

      expect(driver.items, hasLength(2));
      expect(paint.value.shape, driver.items.last);
      expect(driver.steps, 1);
      final [first as PaintShape$Bubble, second as PaintShape$Bubble] =
          driver.items;
      // The tail comes along.
      expect(
        second.tail.x - second.box.center.x,
        closeTo(first.tail.x - first.box.center.x, 0.05),
      );
    });

    test('goes to the right and down as seen', () {
      paint
        ..viewChanged(PaintDriver.view(degrees: 90))
        ..addShape(PaintShapeKind.rectangle)
        ..duplicateShape();

      final [first as PaintShape$Figure, second as PaintShape$Figure] =
          driver.items;
      // Right is up in the picture, and down is right.
      expect(second.box.center.y, lessThan(first.box.center.y));
      expect(second.box.center.x, greaterThan(first.box.center.x));
    });

    test('there is none without a shape, during a gesture or without room', () {
      paint.duplicateShape();
      expect(driver.items, isEmpty);

      paint.addShape(PaintShapeKind.star);
      driver.down(const Offset(200, 200));
      paint.duplicateShape();
      driver.up(const Offset(200, 200));
      expect(driver.items, hasLength(1));

      paint.policy = PaintPolicy.$Desktop.copyWith(maxItems: 1);
      driver.events.clear();
      paint.duplicateShape();
      expect(driver.events, const [PaintEvent$Full()]);
      expect(driver.items, hasLength(1));
    });
  });

  group('a snapping shape', () {
    setUp(() => on(PaintPolicy.$IOS));

    ShapeBox box() => (driver.items.last as PaintShape$Figure).box;

    void go(Offset from, Offset to, {int steps = 40}) {
      for (var i = 1; i <= steps; i++) {
        driver
          ..move(Offset.lerp(from, to, i / steps)!)
          ..wait(20);
      }
    }

    test(
      'is held by the middle, is felt once, shows a line, and gets away',
      () {
        paint.addShape(PaintShapeKind.ellipse);
        driver.down(const Offset(200, 200));
        go(const Offset(200, 200), const Offset(240, 230));
        expect(driver.felt, isEmpty);
        go(const Offset(240, 230), const Offset(204, 230));

        expect(box().center.x, 2000);
        expect(box().center.y, closeTo(1300, 1));
        expect(driver.felt, [PaintHaptic.snap]);
        expect(paint.guides.value, const [
          PaintGuideLine(Offset(200, 100), Offset(200, 300)),
        ]);

        go(const Offset(204, 230), const Offset(220, 230));
        expect(box().center.x, closeTo(2200, 1));
        expect(paint.guides.value, isEmpty);
        driver.up(const Offset(220, 230));
        expect(driver.steps, 2);
      },
    );

    test('its side is held by the picture\'s', () {
      paint.addShape(PaintShapeKind.rectangle);
      driver.down(const Offset(200, 200));
      // 80 wide: its left side is 160 from the picture's.
      go(const Offset(200, 200), const Offset(43, 215), steps: 200);

      expect(box().center.x - box().radiusX, 0);
      expect(paint.guides.value.first.from.dx, 0);
      driver.up(const Offset(43, 215));
      expect(paint.guides.value, isEmpty);
    });

    test('a fast finger is not held', () {
      paint.addShape(PaintShapeKind.ellipse);
      driver.down(const Offset(200, 200));
      go(const Offset(200, 200), const Offset(260, 230));
      driver
        ..move(const Offset(203, 230))
        ..up(const Offset(203, 230));

      expect(box().center.x, closeTo(2030, 1));
      expect(driver.felt, isEmpty);
    });

    test('its turn is held at 45 degrees, as seen', () {
      paint
        ..viewChanged(PaintDriver.view(degrees: 10))
        ..addShape(PaintShapeKind.rectangle);
      expect(box().angle.degrees, closeTo(-10, 0.01));
      final top = driver.paint.handles.value[PaintHandle.turn]!;
      driver.down(top);
      for (var degrees = 0.0; degrees <= 45.3; degrees += 0.3) {
        final angle = (degrees - 90) * math.pi / 180;
        driver
          ..move(const Offset(200, 200) + Offset.fromDirection(angle, 40))
          ..wait(20);
      }

      expect(box().angle.degrees, closeTo(35, 0.001));
      expect(driver.felt, [PaintHaptic.snap]);
    });

    test('an arrow and a corner stay free', () {
      paint
        ..policy = PaintPolicy.$IOS.copyWith(handleReach: 5)
        ..addShape(PaintShapeKind.arrow);
      driver.down(const Offset(200, 215));
      go(const Offset(200, 215), const Offset(240, 215));
      go(const Offset(240, 215), const Offset(203, 215));
      driver.up(const Offset(203, 215));
      expect((driver.items.single as PaintShape$Arrow).tip.x, closeTo(2030, 1));

      paint
        ..clear()
        ..addShape(PaintShapeKind.rectangle);
      final corner = paint.handles.value[PaintHandle.bottomRight]!;
      driver.down(corner);
      go(corner, const Offset(396, 230));
      expect(box().center.x + box().radiusX, closeTo(3960, 1));
      expect(driver.felt, isEmpty);
    });

    test('a gesture taken away leaves the shape and no line', () {
      paint.addShape(PaintShapeKind.ellipse);
      final before = driver.items;
      driver.down(const Offset(200, 200));
      go(const Offset(200, 200), const Offset(240, 230));
      go(const Offset(240, 230), const Offset(203, 230));
      paint.pointerCancel(1);

      expect(driver.items, before);
      expect(paint.guides.value, isEmpty);
    });

    test('with an easing it is at its place when the finger lifts midway', () {
      on(PaintPolicy.$Android.copyWith(snapping: () => const CanvasSnapping()));
      paint.addShape(PaintShapeKind.ellipse);
      driver.down(const Offset(200, 200));
      go(const Offset(200, 200), const Offset(240, 200));
      go(const Offset(240, 200), const Offset(206, 200));
      driver.wait(200);
      expect(box().center.x, isNot(2000));
      driver.wait(100);
      driver.up(const Offset(206, 200));

      expect(box().center.x, 2000);
    });
  });

  group('Shift', () {
    setUp(() => on(PaintPolicy.$Web));

    List<(double, double)> places() => [
      for (final point in driver.stroke.path.points) (point.x, point.y),
    ];

    test('draws one straight line from where it was pressed, at a multiple of '
        '45 degrees as seen, and the hand goes on from its end', () {
      driver
        ..down(const Offset(100, 200))
        ..move(const Offset(140, 210))
        ..move(const Offset(180, 160), shift: true)
        ..move(const Offset(190, 165), shift: true);
      // Along the slant, as far as the pointer is.
      expect(places().last.$1, closeTo(1875, 1));
      expect(places().last.$2, closeTo(625, 1));

      driver
        ..move(const Offset(240, 165))
        ..up(const Offset(240, 165));
      expect(places(), hasLength(6));
      expect(places()[1], (1400, 1100));
      expect(places()[4], places()[3]);
      expect(places().last, (2400, 650));
    });

    test('is straight on the screen where the picture is turned', () {
      final view = PaintDriver.view(degrees: 30);
      paint.viewChanged(view);
      driver
        ..down(const Offset(150, 200))
        ..move(const Offset(230, 212), shift: true)
        ..up(const Offset(230, 212));

      final [first, last] = [
        for (final (x, y) in places()) view.toCanvas(Offset(x, y)),
      ];
      expect(first.dy, closeTo(last.dy, 0.01));
      expect(last.dx, closeTo(230, 0.01));
    });

    test('pressed on a finger that rests it is a dot', () {
      driver
        ..down(const Offset(150, 200))
        ..move(const Offset(153, 200), shift: true)
        ..up(const Offset(153, 200));

      expect(places(), hasLength(1));
    });
  });
}
