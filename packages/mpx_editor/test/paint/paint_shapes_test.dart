import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'paint_driver.dart';

void main() {
  test('a colour that was only tried is a step once the shape is let go '
      'of', () {
    final driver = PaintDriver();
    const red = EditColor(0xFFFF0001);
    driver.paint
      ..addShape(PaintShapeKind.ellipse)
      ..setColor(red, isDone: false);
    expect(driver.steps, 1);
    driver.paint
      ..releaseShape()
      ..releaseShape();
    expect(driver.steps, 2);
    final step = driver.events.last as PaintEvent$Step;
    expect((step.paint!.items.single as PaintShape).color, red);
  });

  late PaintDriver driver;
  late PaintController paint;

  void on(PaintPolicy policy) {
    driver = PaintDriver(policy);
    paint = driver.paint;
  }

  setUp(() => on(PaintPolicy.$IOS));

  ShapeBox box() => switch (paint.value.shape!) {
    PaintShape$Figure(:final box) || PaintShape$Bubble(:final box) => box,
    PaintShape$Arrow() => throw StateError('An arrow has no box'),
  };
  PaintShape$Arrow arrow() => paint.value.shape! as PaintShape$Arrow;

  group('the keys of a desktop', () {
    Offset handle(PaintHandle handle) => paint.handles.value[handle]!;
    double turnOf(ShapeBox box) => box.angle.degrees.remainder(360);

    for (final (name, policy, stretch, keeps) in [
      ('desktop', PaintPolicy.$Desktop, false, true),
      ('desktop with Ctrl', PaintPolicy.$Desktop, true, false),
      ('web', PaintPolicy.$Web, false, false),
      ('Android', PaintPolicy.$Android, false, false),
    ]) {
      test('a corner on $name ${keeps ? 'keeps the' : 'changes'} '
          'proportions', () {
        on(policy);
        paint.addShape(PaintShapeKind.rectangle);
        final before = box();
        final corner = handle(PaintHandle.bottomRight);
        final opposite = handle(PaintHandle.topLeft);
        driver
          ..down(corner)
          ..move(corner + const Offset(60, 0), stretch: stretch);
        final after = box();
        expect(after.radiusX, greaterThan(before.radiusX));
        expect(
          after.radiusX / after.radiusY,
          keeps
              ? closeTo(before.radiusX / before.radiusY, 1e-6)
              : greaterThan(before.radiusX / before.radiusY * 1.1),
        );
        expect(
          handle(PaintHandle.topLeft),
          within(distance: 0.01, from: opposite),
        );
      });
    }

    test('pulled over the other corner it goes on from there, and never '
        'is flat', () {
      on(PaintPolicy.$Desktop);
      paint.addShape(PaintShapeKind.rectangle);
      final from = handle(PaintHandle.bottomRight);
      final opposite = handle(PaintHandle.topLeft);
      driver
        ..down(from)
        ..move(opposite);
      expect(box().radiusX, greaterThanOrEqualTo(1));
      expect(box().radiusY, greaterThanOrEqualTo(1));
      driver.move(opposite - (from - opposite) / 2);
      expect(
        handle(PaintHandle.topLeft).dx,
        closeTo((opposite - (from - opposite) / 2).dx, 0.01),
      );
    });

    test('Shift turns a box by its handle at multiples of 45 degrees', () {
      on(PaintPolicy.$Desktop);
      paint.addShape(PaintShapeKind.rectangle);
      final before = box();
      final top = handle(PaintHandle.turn);
      final center = Offset(before.center.x / 10, before.center.y / 10 + 100);
      driver
        ..down(top)
        ..move(center + const Offset(50, -40), shift: true);
      expect(turnOf(box()), closeTo(45, 0.01));
      driver.move(center + const Offset(50, -40));
      expect(turnOf(box()), closeTo(51.34, 0.01));
      expect(box().radiusX, before.radiusX);
    });

    test('and a star, which keeps its size, also on a picture that is turned '
        'and mirrored', () {
      for (final (degrees, mirrored) in [
        (0.0, false),
        (90.0, false),
        (90.0, true),
      ]) {
        on(PaintPolicy.$Desktop);
        paint
          ..viewChanged(PaintDriver.view(degrees: degrees, mirrored: mirrored))
          ..addShape(PaintShapeKind.star);
        final before = box();
        final from = handle(PaintHandle.point);
        const center = Offset(200, 200);
        final way = from - center;
        driver
          ..down(from)
          ..move(
            center +
                Offset.fromDirection(way.direction + math.pi / 180 * 50, 90),
            shift: true,
          );
        final now = handle(PaintHandle.point) - center;
        expect(now.distance, closeTo(way.distance, 0.01));
        expect(
          now.direction - way.direction,
          closeTo(math.pi / 4, 0.001),
          reason: '$degrees $mirrored',
        );
        expect(box().radiusX, closeTo(before.radiusX, 0.1));
      }
    });

    test("and an arrow's end around the other", () {
      on(PaintPolicy.$Desktop);
      paint.addShape(PaintShapeKind.arrow);
      final tail = handle(PaintHandle.tail);
      driver
        ..down(handle(PaintHandle.tip))
        ..move(tail + const Offset(60, 50), shift: true);
      final way = handle(PaintHandle.tip) - tail;
      expect(way.direction, closeTo(math.pi / 4, 0.001));
      expect(way.distance, closeTo(const Offset(60, 50).distance, 0.01));
    });
  });
  Offset at(PaintHandle handle) => paint.handles.value[handle]!;

  Matcher near(double x, double y) => isA<SourcePoint>()
      .having((point) => point.x, 'x', closeTo(x, 0.1))
      .having((point) => point.y, 'y', closeTo(y, 0.1));

  void pull(PaintHandle handle, Offset by) =>
      driver.draw(at(handle), at(handle) + by);

  test('a new shape is in the middle, selected, with handles; one step', () {
    const boxed = {
      PaintHandle.topLeft,
      PaintHandle.topRight,
      PaintHandle.bottomLeft,
      PaintHandle.bottomRight,
      PaintHandle.turn,
    };
    const handles = {
      PaintShapeKind.rectangle: boxed,
      PaintShapeKind.ellipse: boxed,
      PaintShapeKind.star: {PaintHandle.point},
      PaintShapeKind.bubble: {...boxed, PaintHandle.tail},
      PaintShapeKind.arrow: {
        PaintHandle.tail,
        PaintHandle.tip,
        PaintHandle.middle,
        PaintHandle.head,
      },
    };
    for (final kind in PaintShapeKind.values) {
      on(PaintPolicy.$IOS);
      paint.addShape(kind);

      expect(driver.items, [paint.value.shape], reason: kind.name);
      expect(paint.handles.value.keys, handles[kind], reason: kind.name);
      expect(driver.steps, 1, reason: kind.name);
      if (kind != PaintShapeKind.arrow) {
        expect(box().center, near(2000, 1000));
        // A fifth of the shorter side.
        expect(box().radiusX, closeTo(400, 0.1));
      }
    }
  });

  test('a burst of taps on a shape leaves one, a second choice takes its '
      'place, and a changed one stays', () {
    for (var i = 0; i < 5; i++) {
      paint.addShape(PaintShapeKind.star);
    }
    expect(driver.items, hasLength(1));
    expect(driver.steps, 1);

    paint.addShape(PaintShapeKind.ellipse);
    expect(driver.items, hasLength(1));

    driver.draw(const Offset(200, 200), const Offset(220, 200));
    paint.addShape(PaintShapeKind.ellipse);
    expect(driver.items, hasLength(2));
  });

  test('zoomed in, it is in the middle of what is seen and as large on '
      'screen; in a turned and mirrored result it stands upright', () {
    final base = PaintDriver.view(zoom: 4);
    paint
      ..viewChanged(base)
      ..addShape(PaintShapeKind.rectangle);
    expect(box().radiusX, closeTo(100, 0.1));

    on(PaintPolicy.$IOS);
    paint
      ..viewChanged(PaintDriver.view(degrees: 30, mirrored: true))
      ..addShape(PaintShapeKind.rectangle);
    expect(at(PaintHandle.turn).dx, closeTo(200, 0.1));
    expect(at(PaintHandle.turn).dy, closeTo(160, 0.1));
    expect(
      at(PaintHandle.topLeft).dy,
      closeTo(at(PaintHandle.topRight).dy, 0.1),
    );
  });

  test('without a canvas it is in the middle of the picture', () {
    paint
      ..viewChanged(null)
      ..addShape(PaintShapeKind.ellipse);

    expect(box().center, near(2000, 1000));
    expect(paint.handles.value, isEmpty);
  });

  test('a touch elsewhere lets go of it and does nothing else', () {
    paint.addShape(PaintShapeKind.rectangle);
    driver.draw(const Offset(20, 120), const Offset(80, 120));

    expect(paint.value.shape, isNull);
    expect(driver.items, hasLength(1));
    expect(driver.steps, 1);

    driver.draw(const Offset(20, 120), const Offset(80, 120));
    expect(driver.items, hasLength(2));
  });

  test('another brush lets go of it', () {
    paint
      ..addShape(PaintShapeKind.rectangle)
      ..setBrush(PaintBrush.neon);

    expect(paint.value.shape, isNull);
    expect(driver.items, hasLength(1));
  });

  test('a finger on it moves it; one step when it lifts, none when it came '
      'back', () {
    paint.addShape(PaintShapeKind.bubble);
    final tail = at(PaintHandle.tail);
    driver.events.clear();

    driver.drag(const Offset(200, 200), const Offset(230, 190));
    expect(paint.value.phase, const PaintPhase$Reshaping());
    expect(driver.events, isEmpty);
    expect(box().center, near(2300, 900));
    expect(
      (at(PaintHandle.tail) - tail - const Offset(30, -10)).distance,
      lessThan(0.1),
    );
    driver.up();
    expect(driver.steps, 1);

    driver
      ..drag(const Offset(230, 190), const Offset(240, 190))
      ..move(const Offset(230, 190))
      ..up();
    expect(driver.steps, 1);
  });

  test('a corner stretches it, the opposite one stays, turned too', () {
    paint.addShape(PaintShapeKind.rectangle);
    pull(PaintHandle.bottomRight, const Offset(20, 10));
    expect(box().radiusX, closeTo(500, 0.1));
    expect(box().radiusY, closeTo(450, 0.1));
    expect(box().center, near(2100, 1050));

    // To the right: a quarter turn, about the centre.
    final center = box().center;
    driver
      ..down(at(PaintHandle.turn))
      ..move(const Offset(300, 205))
      ..up();
    expect(box().angle.degrees, closeTo(90, 0.1));
    expect(box().center, center);

    final still = at(PaintHandle.topLeft);
    pull(PaintHandle.bottomRight, const Offset(-15, 25));
    expect((at(PaintHandle.topLeft) - still).distance, lessThan(0.1));
  });

  test('a corner pulled over the opposite one turns the box over, never '
      'inside out or to nothing', () {
    paint.addShape(PaintShapeKind.rectangle);
    final still = at(PaintHandle.topLeft);
    driver.drag(at(PaintHandle.bottomRight), still - const Offset(30, 20));
    expect(at(PaintHandle.bottomRight).dx, closeTo(still.dx, 0.1));
    expect(at(PaintHandle.bottomRight).dy, closeTo(still.dy, 0.1));

    driver.move(still);
    expect(box().radiusX, 1);
    expect(box().radiusY, 1);
  });

  test('a star\'s point sets its size and turns it', () {
    paint.addShape(PaintShapeKind.star);
    // Straight up, twice as far as it was.
    driver
      ..down(at(PaintHandle.point))
      ..move(const Offset(200, 120))
      ..up();

    expect(box().radiusX, closeTo(800, 0.1));
    // It was the second point from the top.
    expect(box().angle.degrees, closeTo(-72, 0.1));
  });

  test('a bubble\'s tail goes where it is pulled, but not inside', () {
    paint.addShape(PaintShapeKind.bubble);
    driver.draw(at(PaintHandle.tail), const Offset(300, 120));
    expect(at(PaintHandle.tail).dx, closeTo(300, 0.1));

    // Inside, near the right edge.
    driver.draw(at(PaintHandle.tail), const Offset(230, 200));
    expect(at(PaintHandle.tail).dx, closeTo(240, 0.1));
    expect(at(PaintHandle.tail).dy, closeTo(200, 0.1));
  });

  test('an arrow\'s ends move it, its middle bends it up to a limit, its head '
      'sets the head', () {
    paint.addShape(PaintShapeKind.arrow);
    driver.draw(at(PaintHandle.tail), const Offset(100, 200));
    driver.draw(at(PaintHandle.tip), const Offset(300, 200));
    expect(arrow().tail, near(1000, 1000));
    expect(arrow().tip, near(3000, 1000));

    driver.draw(at(PaintHandle.middle), const Offset(200, 220));
    expect(arrow().bend, closeTo(0.1, 0.001));
    expect(at(PaintHandle.middle).dy, closeTo(220, 0.1));
    driver.draw(at(PaintHandle.middle), const Offset(200, 390));
    expect(arrow().bend, PaintShape$Arrow.maxBend);

    final head = arrow().headLength;
    final tip = at(PaintHandle.tip);
    driver.draw(at(PaintHandle.head), tip + (at(PaintHandle.head) - tip) * 1.5);
    expect(arrow().headLength, closeTo(head * 1.5, 0.5));
    driver.draw(at(PaintHandle.head), tip + (at(PaintHandle.head) - tip) * 20);
    expect(arrow().headLength, closeTo(2000 / 3, 0.1));
  });

  test('held beside its middle, a handle does not jump', () {
    paint.addShape(PaintShapeKind.rectangle);
    final before = box();
    driver
      ..down(at(PaintHandle.bottomRight) + const Offset(9, 4))
      ..move(at(PaintHandle.bottomRight) + const Offset(9, 4));

    expect(box(), before);
  });

  test('two fingers scale, turn and move it, and the one that stays goes on '
      'moving it; all one step', () {
    paint.addShape(PaintShapeKind.rectangle);
    driver.events.clear();
    expect(driver.down(const Offset(190, 200)), isTrue);
    expect(driver.down(const Offset(210, 200), id: 2), isTrue);
    // Twice as far apart, a quarter turn, ten down.
    driver
      ..move(const Offset(200, 190))
      ..move(const Offset(200, 230), id: 2);
    expect(box().radiusX, closeTo(800, 0.1));
    expect(box().angle.degrees, closeTo(90, 0.1));
    expect(box().center, near(2000, 1100));

    driver
      ..up(const Offset(200, 230), 2)
      ..move(const Offset(210, 190))
      ..up();
    expect(box().center, near(2100, 1100));
    expect(driver.steps, 1);
  });

  test('a trackpad pinches it where it is, and the canvas elsewhere', () {
    paint.addShape(PaintShapeKind.rectangle);
    expect(paint.startTransform(const Offset(20, 120)), isFalse);
    expect(paint.startTransform(const Offset(200, 200)), isTrue);
    paint
      ..updateTransform(
        pan: const Offset(10, 0),
        scale: 1.5,
        rotation: math.pi / 2,
      )
      ..endTransform();

    expect(box().radiusX, closeTo(600, 0.1));
    expect(box().angle.degrees, closeTo(90, 0.1));
    expect(box().center, near(2100, 1000));
    expect(driver.steps, 2);
  });

  test('a cancelled change goes back to before the first finger', () {
    paint.addShape(PaintShapeKind.rectangle);
    final before = paint.value.shape;
    driver
      ..down(const Offset(190, 200))
      ..move(const Offset(195, 210))
      ..down(const Offset(230, 200), id: 2)
      ..move(const Offset(260, 230), id: 2)
      ..paint.pointerCancel(1);

    expect(paint.value.shape, before);
    expect(paint.value.isReady, isTrue);
    expect(driver.steps, 1);
  });

  test('taken again it keeps its place among the strokes, and a stroke over '
      'it is not in the way', () {
    paint.addShape(PaintShapeKind.rectangle);
    driver
      ..tap(const Offset(20, 120))
      ..draw(const Offset(100, 200), const Offset(300, 200))
      ..tap(const Offset(200, 200));
    expect(paint.value.shape, driver.items.first);

    driver.draw(const Offset(200, 200), const Offset(200, 220));
    expect(driver.items.first, paint.value.shape);
    expect(driver.items.last, isA<PaintItem$Stroke>());
    expect(box().center, near(2000, 1200));
  });

  test('colour, size and fill change the selected shape; while they are being '
      'chosen it is no step', () {
    const blue = EditColor(0xFF0A84FF);
    paint.addShape(PaintShapeKind.rectangle);
    final thin = paint.value.shape!.thickness;
    driver.events.clear();
    for (final size in const [0.4, 0.6, 0.8]) {
      paint.setSize(size, isDone: false);
    }
    expect(paint.value.shape!.thickness, greaterThan(thin));
    expect(driver.events, isEmpty);
    paint.setSize(0.8);
    expect(driver.steps, 1);

    paint
      ..setColor(blue)
      ..setFillsShapes(fills: true);
    expect(driver.steps, 3);
    expect(paint.value.shape!.color, blue);
    expect((paint.value.shape! as PaintShape$Figure).filled, isTrue);
  });

  test('a shape takes the brush in hand, or the pen for one without a '
      'colour', () {
    paint
      ..setBrush(PaintBrush.marker)
      ..addShape(PaintShapeKind.star);
    expect(
      paint.value.shape!.color,
      paint.value.tools[PaintBrush.marker]!.color,
    );
    paint
      ..clear()
      ..setBrush(PaintBrush.eraser)
      ..addShape(PaintShapeKind.star);
    expect(paint.value.shape!.color, paint.value.tools[PaintBrush.pen]!.color);
  });

  test('remove takes only it, once', () {
    driver.tap(const Offset(100, 150));
    paint
      ..addShape(PaintShapeKind.star)
      ..removeShape()
      ..removeShape();

    expect(driver.items, hasLength(1));
    expect(driver.steps, 3);
    expect(paint.handles.value, isEmpty);
  });

  test('an undo keeps it selected while it is there', () {
    paint.addShape(PaintShapeKind.rectangle);
    final before = paint.value.paint;
    driver.draw(const Offset(200, 200), const Offset(230, 200));

    paint.restore(before);
    expect(paint.value.shape, before!.items.single);
    paint.restore(null);
    expect(paint.value.shape, isNull);
    expect(paint.handles.value, isEmpty);
  });
}
