import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'paint_driver.dart';

/// What the paint does while a finger rests, and after it has lifted.
void main() {
  late PaintDriver driver;
  late PaintController paint;

  void on(PaintPolicy policy) {
    driver = PaintDriver(policy);
    paint = driver.paint;
  }

  setUp(() => on(PaintPolicy.$Android));

  group('a fill', () {
    const middle = Offset(200, 200);

    test('grows from the finger, is felt once and is one step, and the finger '
        'does nothing more', () {
      driver
        ..down(middle)
        ..wait(490);
      expect(driver.items, isEmpty);

      driver.wait(100);
      expect(driver.felt, [PaintHaptic.fill]);
      expect(paint.value.phase, const PaintPhase$Finishing());
      expect(paint.value.isReady, isFalse);
      final growing = driver.stroke.size;
      expect(growing, lessThan(4500));
      driver.wait(100);
      expect(driver.stroke.size, greaterThan(growing));
      expect(driver.steps, 0);

      driver.wait(500);
      final [dot as PaintItem$Stroke] = driver.items;
      expect(dot.brush, PaintBrush.pen);
      expect(
        (dot.path.points.single.x, dot.path.points.single.y),
        (2000, 1000),
      );
      expect(dot.size, greaterThan(4472));
      expect(driver.steps, 1);

      driver
        ..move(const Offset(100, 100))
        ..up(const Offset(100, 100));
      expect(driver.items, [dot]);
      expect(paint.value.isReady, isTrue);
      expect(driver.felt, hasLength(1));
      // Nothing is left that waits.
      expect(paint.needsFrames.value, isFalse);
    });

    test('goes on when the finger lifts, and is there at once for the next '
        'touch, which counts', () {
      driver
        ..down(middle)
        ..wait(520)
        ..up(middle)
        ..wait(10);
      expect(paint.value.phase, const PaintPhase$Finishing());
      expect(driver.steps, 0);

      driver.draw(const Offset(50, 150), const Offset(90, 150));
      final [fill as PaintItem$Stroke, stroke as PaintItem$Stroke] =
          driver.items;
      expect(fill.size, greaterThan(4472));
      expect(stroke.path.points.length, greaterThan(1));
      expect(driver.steps, 2);
      expect(paint.value.isReady, isTrue);
    });

    test('under the finger that made it takes every other touch, which does '
        'nothing', () {
      driver
        ..down(middle)
        ..wait(520);
      for (var id = 2; id < 7; id++) {
        expect(driver.down(const Offset(50, 150), id: id), isTrue);
        driver
          ..move(const Offset(90, 150), id: id)
          ..wait(10);
        if (id.isEven) driver.up(const Offset(90, 150), id);
      }
      expect(paint.startTransform(middle), isTrue);
      driver.paint.pointerCancel(3);
      driver.paint.addShape(PaintShapeKind.star);
      expect(paint.value.phase, const PaintPhase$Finishing());
      driver.wait(600);

      expect(driver.items, hasLength(1));
      expect(driver.steps, 1);
      // Those that are still down do nothing.
      driver
        ..move(const Offset(50, 190), id: 5)
        ..up(const Offset(50, 190), 5)
        ..up(middle);
      expect(paint.value.isReady, isTrue);
      driver.draw(const Offset(50, 150), const Offset(90, 150));
      expect(driver.items, hasLength(2));
    });

    test('does not come for a finger that goes on', () {
      driver
        ..down(middle)
        ..wait(300)
        ..move(const Offset(207, 200))
        ..wait(1000)
        ..up(const Offset(207, 200));

      expect(driver.stroke.size, lessThan(1000));
      expect(driver.felt, isEmpty);
    });

    test('a trembling finger still fills', () {
      driver.down(middle);
      for (var i = 0; i < 60; i++) {
        driver
          ..move(middle + Offset(i.isEven ? 1 : -1, 0))
          ..wait(10);
      }
      expect(driver.felt, [PaintHaptic.fill]);
    });

    test('is drawn by the brush in hand', () {
      PaintItem$Stroke fill(PaintBrush brush) {
        paint.setBrush(brush);
        driver
          ..down(middle)
          ..wait(1000)
          ..up(middle);
        return driver.stroke;
      }

      expect(fill(PaintBrush.marker).brush, PaintBrush.pen);
      expect(driver.stroke.color, paint.value.tool.color);
      expect(fill(PaintBrush.neon).brush, PaintBrush.pen);
      expect(fill(PaintBrush.arrow).brush, PaintBrush.pen);
      expect(fill(PaintBrush.blur).brush, PaintBrush.blur);
      expect(fill(PaintBrush.eraser).brush, PaintBrush.eraser);

      on(PaintPolicy.$IOS);
      fill(PaintBrush.marker);
      expect(driver.stroke.color.argb >>> 24, closeTo(255 * 0.7, 1));
    });

    test('an eraser has nothing to clear on an empty paint', () {
      paint.setBrush(PaintBrush.eraser);
      driver
        ..down(middle)
        ..wait(1000)
        ..up(middle);

      expect(driver.items, isEmpty);
      expect(driver.felt, isEmpty);
    });

    test('where it is offered first, a finger that goes on draws', () {
      on(PaintPolicy.$IOS);
      driver
        ..down(middle)
        ..wait(550);
      expect(driver.items, hasLength(1));
      expect(driver.felt, isEmpty);

      driver.move(const Offset(220, 200));
      expect(driver.stroke.path.points.length, greaterThan(1));
      driver
        ..wait(1000)
        ..up(const Offset(220, 200));
      expect(driver.items, hasLength(1));
      expect(driver.stroke.size, lessThan(1000));
    });

    test('a finger that rests on a shape is about the shape', () {
      on(PaintPolicy.$IOS);
      paint.addShape(PaintShapeKind.rectangle);
      driver
        ..tap(const Offset(20, 20))
        ..down(middle)
        ..wait(2000)
        ..up(middle);

      expect(driver.items, hasLength(1));
      expect(paint.value.shape, isNotNull);
    });

    test('a second finger that zooms takes it back before it has begun', () {
      driver
        ..down(middle)
        ..wait(400)
        ..down(const Offset(100, 200), id: 2)
        ..paint.pointerCancel(1)
        ..wait(1000);

      expect(driver.items, isEmpty);
      expect(driver.felt, isEmpty);
    });

    test('without room it is told, once', () {
      on(PaintPolicy.$Android.copyWith(maxItems: 1));
      driver
        ..tap(middle)
        ..events.clear()
        ..down(middle)
        ..wait(2000)
        ..up(middle);

      expect(driver.events, const [PaintEvent$Full()]);
      expect(driver.items, hasLength(1));
    });

    test('another view of the picture ends it at once; a restored paint drops '
        'it', () {
      driver
        ..down(middle)
        ..wait(550);
      paint.viewChanged(PaintDriver.view(zoom: 2));
      expect(driver.items, hasLength(1));
      expect(driver.steps, 1);
      expect(paint.value.isReady, isTrue);

      driver
        ..down(middle)
        ..wait(550);
      paint.restore(null);
      driver.wait(1000);
      expect(driver.items, isEmpty);
      expect(driver.steps, 1);
    });
  });

  group('a stroke that looks like a shape', () {
    test('is offered as one after a pause, and becomes it when the finger '
        'lifts: one step', () {
      driver.follow(PaintDrawings.circle);
      final last = PaintDrawings.circle.last;
      driver.wait(140);
      expect(driver.items, hasLength(1));

      driver.wait(200);
      expect(driver.felt, [PaintHaptic.shapeOffered]);
      expect(driver.items, [isA<PaintItem$Stroke>(), isA<PaintShape$Figure>()]);
      expect(paint.value.phase, const PaintPhase$Drawing());

      driver.up(last);
      expect(driver.felt.last, PaintHaptic.shapeTaken);
      expect(paint.value.phase, const PaintPhase$Finishing());
      driver.wait(400);

      final [circle as PaintShape$Figure] = driver.items;
      expect(circle.kind, FigureKind.ellipse);
      expect(circle.box.center.x, closeTo(2000, 20));
      expect(circle.box.radiusX, closeTo(500, 20));
      expect(circle.filled, isFalse);
      expect(circle.color, paint.value.tool.color);
      expect(driver.steps, 1);
      // Final, as every shape that was let go of here.
      expect(paint.value.shape, isNull);
    });

    test('stays a stroke for a finger that goes on', () {
      driver
        ..follow(PaintDrawings.circle)
        ..wait(300);
      expect(driver.items, hasLength(2));

      driver.move(PaintDrawings.circle.last + const Offset(20, 0));
      expect(driver.items, hasLength(1));
      driver
        ..move(PaintDrawings.circle.last + const Offset(80, 0))
        ..wait(300)
        ..up();
      expect(driver.items.single, isA<PaintItem$Stroke>());
    });

    test('stays a stroke without a pause, or when it took too long', () {
      driver
        ..follow(PaintDrawings.circle)
        ..up(PaintDrawings.circle.last);
      expect(driver.stroke.path.points.length, greaterThan(20));
      expect(driver.felt, isEmpty);

      driver
        ..follow(PaintDrawings.circle.sublist(0, 25))
        ..wait(2900);
      PaintDrawings.circle.skip(25).forEach(driver.move);
      driver
        ..wait(500)
        ..up(PaintDrawings.circle.last);
      expect(driver.felt, isEmpty);
    });

    test('a line and a brush that is no pen are left alone', () {
      driver
        ..follow(PaintDrawings.line)
        ..wait(500)
        ..up(PaintDrawings.line.last);
      expect(driver.items.single, isA<PaintItem$Stroke>());

      paint.setBrush(PaintBrush.neon);
      driver
        ..follow(PaintDrawings.circle)
        ..wait(500)
        ..up(PaintDrawings.circle.last);
      expect(driver.items.last, isA<PaintItem$Stroke>());
      expect(driver.felt, isEmpty);
    });

    test('an arrow points where it was drawn to, and a marker\'s shape looks '
        'as a marker does', () {
      paint.setBrush(PaintBrush.marker);
      driver
        ..follow(PaintDrawings.arrow)
        ..wait(300)
        ..up(PaintDrawings.arrow.last)
        ..wait(500);

      final [arrow as PaintShape$Arrow] = driver.items;
      expect(arrow.tail.x, closeTo(1400, 10));
      expect(arrow.tip.x, closeTo(2600, 50));
      expect(arrow.tip.y, closeTo(1000, 30));
      expect(arrow.color.argb >>> 24, closeTo(255 * 0.4, 1));
      expect(arrow.thickness, greaterThan(paint.value.tool.size));
    });

    test('is upright for who sees the picture turned', () {
      paint.viewChanged(PaintDriver.view(degrees: 90, mirrored: true));
      driver
        ..follow(PaintDrawings.circle)
        ..wait(300)
        ..up(PaintDrawings.circle.last)
        ..wait(500);

      final box = (driver.items.single as PaintShape$Figure).box;
      expect(box.angle.degrees.abs(), closeTo(90, 0.01));
      expect(box.center.x, closeTo(2000, 20));
      expect(box.center.y, closeTo(1000, 20));
    });

    test('a second finger takes stroke and offer away', () {
      driver
        ..follow(PaintDrawings.circle)
        ..wait(300)
        ..down(const Offset(20, 20), id: 2)
        ..paint.pointerCancel(1)
        ..wait(500);

      expect(driver.items, isEmpty);
      expect(driver.steps, 0);
    });
  });

  group('an arrow\'s head', () {
    const from = Offset(100, 200);
    const to = Offset(200, 200);

    setUp(() => paint.setBrush(PaintBrush.arrow));

    test('is not there while the line is drawn, and grows when it is let go '
        'of', () {
      driver.drag(from, to);
      expect(driver.stroke.brush, PaintBrush.pen);

      driver.up(to);
      expect(driver.steps, 0);
      expect(paint.value.phase, const PaintPhase$Finishing());
      driver.wait(50);
      expect(driver.stroke.brush, PaintBrush.pen);
      expect(driver.felt, isEmpty);
      driver.wait(50);
      expect(driver.felt, [PaintHaptic.arrowHead]);
      driver.wait(200);

      expect(driver.stroke.brush, PaintBrush.arrow);
      expect(driver.items, hasLength(1));
      expect(driver.steps, 1);
    });

    test('a burst of strokes: each is there, and the next one ends the head '
        'that grows', () {
      for (var i = 0; i < 6; i++) {
        driver
          ..draw(from, to)
          ..wait(100);
      }
      expect(driver.items, hasLength(6));
      driver.wait(500);

      expect(driver.steps, 6);
      expect(
        driver.items,
        everyElement(
          isA<PaintItem$Stroke>().having(
            (stroke) => stroke.brush,
            'brush',
            PaintBrush.arrow,
          ),
        ),
      );
    });

    const red = EditColor(0xFFFF0001);
    for (final (name, command, check)
        in <
          (
            String,
            void Function(PaintController paint),
            bool Function(PaintState state),
          )
        >[
          (
            'the brush',
            (paint) => paint.setBrush(PaintBrush.marker),
            (state) => state.brush == PaintBrush.marker,
          ),
          (
            'the colour',
            (paint) => paint.setColor(red),
            (state) => state.tool.color == red,
          ),
          (
            'the size',
            (paint) => paint.setSize(0.9),
            (state) => state.tool.size == 0.9,
          ),
          (
            'a shape',
            (paint) => paint.addShape(PaintShapeKind.ellipse),
            (state) => state.shape != null,
          ),
          ('clear', (paint) => paint.clear(), (state) => state.paint == null),
        ]) {
      test('$name is taken while a head grows, which is there at once', () {
        driver.draw(from, to);
        final steps = driver.steps;
        command(paint);
        expect(check(paint.value), isTrue);
        expect(driver.steps, greaterThan(steps));
        final arrow = driver.events.whereType<PaintEvent$Step>().first.paint!;
        expect(
          (arrow.items.single as PaintItem$Stroke).brush,
          PaintBrush.arrow,
        );
      });
    }

    test('a dot has none, and does not wait', () {
      driver.tap(from);

      expect(paint.value.isReady, isTrue);
      expect(driver.steps, 1);
    });
  });
}
