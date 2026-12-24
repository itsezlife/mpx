import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import 'paint_driver.dart';

void main() {
  late PaintDriver driver;
  late PaintController paint;

  void on(PaintPolicy policy) {
    driver = PaintDriver(policy);
    paint = driver.paint;
  }

  setUp(() => on(PaintPolicy.$Android));

  test('one finger draws a stroke in source space, seen while it is drawn', () {
    driver.drag(const Offset(100, 150), const Offset(200, 150));

    expect(paint.value.phase, const PaintPhase$Drawing());
    expect(paint.value.isReady, isFalse);
    final live = driver.stroke;
    // A tenth of the size, its top at 100.
    expect((live.path.points.first.x, live.path.points.first.y), (1000, 500));
    expect((live.path.points.last.x, live.path.points.last.y), (2000, 500));
    expect(live.brush, PaintBrush.pen);
    expect(live.color, paint.value.tool.color);
    expect(driver.events, isEmpty);

    driver.up(const Offset(200, 150));

    // Let go of, it is what was seen.
    expect(driver.stroke, live);
    expect(paint.value.isReady, isTrue);
    expect(driver.events, [PaintEvent$Step(paint.value.paint)]);
  });

  test('a tap is a dot, seen when the finger lifts', () {
    driver.down(const Offset(100, 150));
    driver.move(const Offset(102, 151));
    expect(driver.items, isEmpty);

    driver.up(const Offset(102, 151));

    expect(driver.stroke.path.points, hasLength(1));
    expect(driver.stroke.path.points.single.width, 1);
    expect(driver.steps, 1);
  });

  test('a burst of taps is as many dots', () {
    for (var i = 0; i < 10; i++) {
      driver.tap(const Offset(100, 150));
    }

    expect(driver.items, hasLength(10));
    expect(driver.steps, 10);
  });

  test(
    'a second finger ends the stroke without a trace and is the canvas\'s',
    () {
      driver.draw(const Offset(50, 150), const Offset(90, 150));
      final before = paint.value;
      driver.events.clear();

      driver.drag(const Offset(100, 150), const Offset(200, 150));
      expect(driver.items, hasLength(2));
      expect(driver.down(const Offset(300, 200), id: 2), isFalse);

      expect(paint.value, before);
      // The canvas takes the first one away; until then it draws no more.
      driver
        ..move(const Offset(220, 150))
        ..paint.pointerCancel(1)
        ..up(const Offset(220, 150));
      expect(paint.value, before);
      expect(driver.events, isEmpty);
    },
  );

  test('a second finger that comes at once leaves no dot, not even for a '
      'moment', () {
    var seen = 0;
    paint.addListener(() => seen += paint.value.paint == null ? 0 : 1);
    driver
      ..down(const Offset(100, 150))
      ..down(const Offset(200, 150), id: 2)
      ..paint.pointerCancel(1);

    expect(seen, 0);
    expect(driver.items, isEmpty);
  });

  test('a pointer the system takes away leaves no trace either', () {
    driver
      ..drag(const Offset(100, 150), const Offset(200, 150))
      ..paint.pointerCancel(1);

    expect(driver.items, isEmpty);
    expect(driver.events, isEmpty);
    expect(paint.value.isReady, isTrue);
  });

  test('a brush keeps its size on screen: zoomed in it takes in less of the '
      'picture', () {
    for (final policy in const [
      PaintPolicy.$Android,
      PaintPolicy.$IOS,
      PaintPolicy.$Desktop,
      PaintPolicy.$Web,
    ]) {
      on(policy);
      driver.tap(const Offset(200, 200));
      final whole = driver.stroke.size;
      paint.viewChanged(PaintDriver.view(zoom: 4));
      driver.tap(const Offset(200, 200));

      expect(driver.stroke.size, closeTo(whole / 4, 0.02));
    }
  });

  test('a turned and mirrored result is drawn on where the finger is', () {
    final view = PaintDriver.view(degrees: 90, mirrored: true);
    paint.viewChanged(view);
    driver.tap(const Offset(230, 120));

    final point = driver.stroke.path.points.single;
    final shown = view.toCanvas(Offset(point.x, point.y));
    expect(shown.dx, closeTo(230, 0.01));
    expect(shown.dy, closeTo(120, 0.01));
  });

  test('a pen draws by its pressure, a finger\'s means nothing', () {
    List<double> widths(PointerDeviceKind kind) {
      driver.down(const Offset(100, 150), kind: kind, pressure: 0.5);
      for (var i = 1; i <= 6; i++) {
        driver.move(Offset(100.0 + i * 10, 150), kind: kind, pressure: 0.5);
      }
      driver.up(const Offset(160, 150));
      return [for (final point in driver.stroke.path.points) point.width];
    }

    expect(widths(PointerDeviceKind.stylus), everyElement(closeTo(0.55, 0.01)));
    expect(widths(PointerDeviceKind.touch).last, 1);
  });

  test('a mouse\'s right button does not draw', () {
    expect(
      paint.pointerDown(
        const CanvasPointer(1, Offset(100, 150), isSecondary: true),
      ),
      isFalse,
    );
  });

  test('an eraser on an empty paint does nothing, and does not move the '
      'picture', () {
    paint.setBrush(PaintBrush.eraser);
    expect(driver.down(const Offset(100, 150)), isTrue);
    driver
      ..move(const Offset(200, 150))
      ..up(const Offset(200, 150));
    expect(driver.items, isEmpty);
    expect(driver.events, isEmpty);

    paint.setBrush(PaintBrush.pen);
    driver.tap(const Offset(100, 150));
    paint.setBrush(PaintBrush.eraser);
    driver.tap(const Offset(100, 150));
    expect(driver.stroke.brush, PaintBrush.eraser);
  });

  test('the blur brush is not there for a video, whatever is asked or '
      'remembered', () async {
    final paint = PaintController(
      source: PaintDriver.picture,
      kind: EditSourceKind.video,
      brush: PaintBrush.blur,
      memory: FakeEditorMemory({
        'paint.tools': const PaintSettingsCodec().encode(
          const PaintSettings(
            brush: PaintBrush.blur,
            tools: {},
            fillsShapes: true,
          ),
        ),
      }),
    );
    await pumpEventQueue();
    expect(paint.value.fillsShapes, isTrue);
    expect(paint.brushes, isNot(contains(PaintBrush.blur)));
    expect(paint.value.brush, PaintBrush.pen);

    paint.setBrush(PaintBrush.blur);
    expect(paint.value.brush, PaintBrush.pen);
  });

  test('the blur brush draws a stroke without a colour', () {
    paint
      ..setBrush(PaintBrush.blur)
      ..setColor(const EditColor(0xFF0A84FF));
    driver.draw(const Offset(100, 150), const Offset(200, 150));

    expect(driver.stroke.brush, PaintBrush.blur);
    expect(driver.stroke.color, const EditColor(0xFF000000));
  });

  test('past the most items nothing is added, and it is told once a try', () {
    on(PaintPolicy.$Android.copyWith(maxItems: 2));
    driver
      ..tap(const Offset(100, 150))
      ..tap(const Offset(120, 150));
    expect(paint.isFull, isTrue);
    driver.events.clear();

    driver.draw(const Offset(100, 180), const Offset(200, 180));
    expect(driver.events, const [PaintEvent$Full()]);
    driver.tap(const Offset(140, 150));
    paint.addShape(PaintShapeKind.star);
    expect(driver.events, List.filled(3, const PaintEvent$Full()));
    expect(driver.items, hasLength(2));

    // Two fingers that would only zoom are no try.
    driver.events.clear();
    driver
      ..down(const Offset(100, 150))
      ..down(const Offset(200, 150), id: 2)
      ..paint.pointerCancel(1);
    expect(driver.events, isEmpty);

    paint.clear();
    driver.tap(const Offset(100, 150));
    expect(driver.items, hasLength(1));
  });

  test('each brush keeps its colour and size', () {
    const blue = EditColor(0xFF0A84FF);
    paint
      ..setColor(blue)
      ..setSize(0.75)
      ..setBrush(PaintBrush.marker);
    expect(paint.value.tool, isNot(PaintTool(color: blue, size: 0.75)));

    paint.setBrush(PaintBrush.pen);
    expect(paint.value.tool, PaintTool(color: blue, size: 0.75));

    // What a host kept is what the next paint starts with.
    final next = PaintController(
      source: PaintDriver.picture,
      tools: paint.value.tools,
    );
    expect(next.value.tools, paint.value.tools);
    // A brush without a colour keeps none.
    paint
      ..setBrush(PaintBrush.eraser)
      ..setColor(blue);
    expect(paint.value.tool.color, isNot(blue));
    expect(driver.steps, 0);
  });

  test('during a gesture commands are dropped', () {
    driver.drag(const Offset(100, 150), const Offset(200, 150));
    final before = paint.value;
    paint
      ..setBrush(PaintBrush.neon)
      ..setColor(const EditColor(0xFF000000))
      ..setSize(1)
      ..setFillsShapes(fills: true)
      ..addShape(PaintShapeKind.star)
      ..releaseShape()
      ..removeShape()
      ..clear();

    expect(paint.value, before);
    driver.up(const Offset(200, 150));
    expect(driver.items, hasLength(1));
  });

  test('clear is one step, and a second one is none', () {
    driver
      ..tap(const Offset(100, 150))
      ..tap(const Offset(120, 150));
    driver.events.clear();
    paint
      ..clear()
      ..clear();

    expect(paint.value.paint, isNull);
    expect(driver.events, const [PaintEvent$Step(null)]);
  });

  test('restore takes a paint as it is, without a step, dropping a stroke', () {
    driver
      ..tap(const Offset(100, 150))
      ..tap(const Offset(120, 150));
    final both = paint.value.paint!;
    driver.events.clear();

    driver.drag(const Offset(100, 150), const Offset(200, 150));
    final one = PaintPart(both.items.take(1));
    paint.restore(one);
    expect(paint.value.paint, one);
    driver.up(const Offset(200, 150));
    expect(paint.value.paint, one);
    expect(driver.events, isEmpty);

    paint.restore(null);
    expect(paint.value.paint, isNull);
  });

  test('a stroke goes on when only the bars move, and ends when the picture '
      'does', () {
    driver.drag(const Offset(100, 150), const Offset(200, 150));
    final view = PaintDriver.view();
    paint.viewChanged(
      CanvasView(
        size: view.size,
        area: const Rect.fromLTWH(0, 50, 400, 300),
        result: view.result,
        matrix: view.matrix,
      ),
    );
    expect(driver.items, hasLength(1));

    paint.viewChanged(PaintDriver.view(zoom: 2));
    expect(driver.items, isEmpty);
    expect(driver.events, isEmpty);
  });

  test('without a canvas pointers are not taken', () {
    paint.viewChanged(null);

    expect(driver.down(const Offset(100, 150)), isFalse);
  });

  test('a stroke in progress shares every finished item', () {
    driver
      ..tap(const Offset(100, 150))
      ..tap(const Offset(120, 150));
    final done = driver.items;
    driver.drag(const Offset(100, 150), const Offset(200, 150));

    expect(driver.items[0], same(done[0]));
    expect(driver.items[1], same(done[1]));
  });
}
