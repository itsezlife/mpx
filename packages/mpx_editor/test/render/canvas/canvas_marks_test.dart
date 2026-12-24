import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../../entities/entities_driver.dart';
import '../../paint/paint_driver.dart';
import 'canvas_harness.dart';

const _back = Color(0xFF004000);

extension on WidgetTester {
  Future<void> showMarks(
    EntitiesDriver driver, {
    bool disableAnimations = false,
    CanvasMarkTokens tokens = const CanvasMarkTokens(),
  }) => show(
    ColoredBox(
      color: _back,
      child: EntityMarks(controller: driver.tool, tokens: tokens),
    ),
    disableAnimations: disableAnimations,
  );

  /// How many pixels within [place] are not the background.
  Future<int> marked(Rect place) async {
    final image = await shot();
    var count = 0;
    for (var y = place.top.round(); y < place.bottom; y++) {
      for (var x = place.left.round(); x < place.right; x++) {
        final at = (y * image.size.width + x) * 4;
        if (image.rgba[at] > 30 || image.rgba[at + 2] > 30) count++;
      }
    }
    return count;
  }

  Future<Color> colourAt(double x, double y) async {
    final image = await shot();
    final at = (y.round() * image.size.width + x.round()) * 4;
    return Color.fromARGB(
      255,
      image.rgba[at],
      image.rgba[at + 1],
      image.rgba[at + 2],
    );
  }
}

void main() {
  const grip = Color(0xFF1A9CFF);
  const everything = Rect.fromLTWH(0, 0, 400, 400);

  testWidgets('a frame with two handles comes and goes with the selection', (
    tester,
  ) async {
    // 100 x 40 in the middle of 200, 150; the frame is 12 further out.
    final driver = EntitiesDriver(
      EntitiesPolicy.$Android,
      entities: [EntitiesDriver.text(at: const Offset(200, 150))],
    );
    await tester.showMarks(driver);
    expect(await tester.marked(everything), 0);

    driver.tool.select(const EntityId('text'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    final early = await tester.colourAt(262, 150);
    await tester.pumpAndSettle();
    expect(await tester.colourAt(262, 150), grip);
    expect(await tester.colourAt(138, 150), grip);
    expect(early, isNot(grip));
    // Dashes: as much line as gap along the top.
    final top = await tester.marked(const Rect.fromLTWH(160, 116, 80, 4));
    expect(top, inInclusiveRange(80, 280));
    expect(await tester.marked(const Rect.fromLTWH(155, 135, 90, 30)), 0);

    driver.tool.select(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(await tester.marked(everything), greaterThan(0));
    await tester.pumpAndSettle();
    expect(await tester.marked(everything), 0);
  });

  for (final (name, tokens, isFramed) in [
    ('a window', CanvasMarkTokens.$Desktop, false),
    ('a phone', const CanvasMarkTokens(), true),
  ]) {
    testWidgets('in $name a text that is typed has '
        '${isFramed ? 'its' : 'no'} frame', (tester) async {
      final driver = EntitiesDriver(
        EntitiesPolicy.$Android,
        entities: [EntitiesDriver.text(at: const Offset(200, 150))],
      );
      driver.tool.select(const EntityId('text'));
      await tester.showMarks(driver, tokens: tokens);
      await tester.pumpAndSettle();
      expect(await tester.marked(everything), greaterThan(0));
      driver.tool.startEdit(const EntityId('text'));
      await tester.pumpAndSettle();
      expect(await tester.marked(everything) > 0, isFramed);
      driver.tool
        ..commitEdit()
        ..select(const EntityId('text'));
      await tester.pumpAndSettle();
      expect(await tester.marked(everything), greaterThan(0));
    });
  }

  testWidgets('without animations it is there at once', (tester) async {
    final driver = EntitiesDriver(
      EntitiesPolicy.$Android,
      entities: [EntitiesDriver.text(at: const Offset(200, 150))],
    );
    await tester.showMarks(driver, disableAnimations: true);
    driver.tool.select(const EntityId('text'));
    await tester.pump();
    await tester.pump();
    expect(await tester.colourAt(262, 150), grip);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('around a sticker it is round, and turns with it', (
    tester,
  ) async {
    final driver = EntitiesDriver(
      EntitiesPolicy.$Android,
      entities: [EntitiesDriver.sticker(at: const Offset(200, 150))],
    );
    driver.tool.select(const EntityId('sticker'));
    await tester.showMarks(driver);
    await tester.pumpAndSettle();
    // The corner of the box is empty, the circle is not.
    expect(await tester.marked(const Rect.fromLTWH(144, 94, 14, 14)), 0);
    expect(
      await tester.marked(const Rect.fromLTWH(180, 94, 40, 8)),
      greaterThan(20),
    );
    expect(await tester.colourAt(252, 150), grip);

    driver.tool.restore(
      EntitiesPart([
        EntitiesDriver.sticker(at: const Offset(200, 150), degrees: 90),
      ]),
    );
    await tester.pumpAndSettle();
    expect(await tester.colourAt(200, 98), grip);
  });

  testWidgets('in a window it is thin dashes on the edge of any entity, there '
      'at once', (tester) async {
    final driver = EntitiesDriver(
      EntitiesPolicy.$Desktop,
      entities: [EntitiesDriver.sticker(at: const Offset(200.5, 150.5))],
    );
    // Without the soft edge every pixel is a dash or a gap.
    await tester.showMarks(
      driver,
      tokens: CanvasMarkTokens.$Desktop.copyWith(
        shadow: const Color(0x00000000),
      ),
    );
    driver.tool.select(const EntityId('sticker'));
    await tester.pump();
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    // A sticker of 80, no further out, and its corners are corners.
    expect(await tester.colourAt(240, 150), const Color(0xFF3CCAEF));
    expect(await tester.colourAt(160, 150), const Color(0xFF3CCAEF));
    expect(await tester.colourAt(160, 110), isNot(_back));
    // Four of line and two of gap: two thirds of 60.
    expect(
      await tester.marked(const Rect.fromLTWH(170, 110, 60, 1)),
      inInclusiveRange(40, 52),
    );
    expect(await tester.marked(const Rect.fromLTWH(170, 108, 60, 1)), 0);
    expect(await tester.marked(const Rect.fromLTWH(170, 112, 60, 1)), 0);
  });

  testWidgets('two fingers have it out of their way', (tester) async {
    final driver = EntitiesDriver(
      EntitiesPolicy.$Android,
      entities: [EntitiesDriver.sticker(at: const Offset(200, 150))],
    );
    driver.tool.select(const EntityId('sticker'));
    await tester.showMarks(driver);
    await tester.pumpAndSettle();
    driver
      ..down(const Offset(190, 150))
      ..down(const Offset(210, 150), id: 2)
      ..move(const Offset(160, 150))
      ..move(const Offset(240, 150), id: 2);
    expect(driver.phase, const EntitiesPhase$Moving(EntityGrip.pinch));
    await tester.pumpAndSettle();
    expect(await tester.colourAt(200, 98), _back);
    expect(await tester.colourAt(252, 150), isNot(grip));
    driver
      ..up(const Offset(160, 150))
      ..up(const Offset(240, 150), id: 2)
      ..pass(1000);
    await tester.pumpAndSettle();
    expect(await tester.marked(everything), greaterThan(100));
  });

  testWidgets('an entity put away does not hand its frame to the next', (
    tester,
  ) async {
    final driver = EntitiesDriver(
      EntitiesPolicy.$Android,
      entities: [
        EntitiesDriver.text(at: const Offset(100, 60)),
        EntitiesDriver.text(id: 'other', at: const Offset(200, 220)),
      ],
    );
    driver.tool.select(const EntityId('text'));
    await tester.showMarks(driver);
    await tester.pumpAndSettle();
    driver.tool.select(const EntityId('other'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(await tester.colourAt(162, 60), _back);
    expect(await tester.colourAt(262, 220), isNot(grip));
  });

  group('a shape', () {
    Future<PaintController> shape(
      WidgetTester tester,
      PaintShapeKind kind,
    ) async {
      final paint = PaintDriver().paint;
      addTearDown(paint.dispose);
      await tester.show(
        ColoredBox(
          color: _back,
          child: CustomPaint(
            painter: PaintMarksPainter(paint),
            size: Size.infinite,
          ),
        ),
      );
      expect(await tester.marked(everything), 0);
      paint.addShape(kind);
      await tester.pump();
      return paint;
    }

    testWidgets('has a handle at every place the engine has one', (
      tester,
    ) async {
      final paint = await shape(tester, PaintShapeKind.bubble);
      expect(paint.handles.value, hasLength(6));
      for (final MapEntry(:key, :value) in paint.handles.value.entries) {
        expect(
          await tester.colourAt(value.dx, value.dy),
          key == PaintHandle.turn
              ? const Color(0xFF2CD058)
              : const Color(0xFF007AFF),
          reason: '$key',
        );
      }
      paint.releaseShape();
      await tester.pump();
      expect(await tester.marked(everything), 0);
    });

    testWidgets('an arrow has a line through its handles', (tester) async {
      final paint = await shape(tester, PaintShapeKind.arrow);
      final handles = paint.handles.value;
      final middle = handles[PaintHandle.middle]!;
      final tail = handles[PaintHandle.tail]!;
      final between = Offset.lerp(middle, tail, 0.5)!;
      expect(
        await tester.marked(
          Rect.fromCenter(center: between, width: 20, height: 20),
        ),
        greaterThan(5),
      );
    });
  });

  testWidgets('the brush under a mouse is a ring as large as its line', (
    tester,
  ) async {
    final driver = PaintDriver(PaintPolicy.$Desktop)..paint.setSize(1);
    driver.paint.hover(
      const CanvasPointer(1, Offset(200, 150), kind: PointerDeviceKind.mouse),
    );
    await tester.show(
      ColoredBox(
        color: _back,
        child: CustomPaint(
          painter: PaintMarksPainter(driver.paint),
          size: Size.infinite,
        ),
      ),
    );
    expect(await tester.marked(everything), greaterThan(60));
    expect(
      await tester.marked(
        Rect.fromCenter(center: const Offset(200, 150), width: 16, height: 16),
      ),
      0,
    );
    expect(
      await tester.marked(
        Rect.fromCenter(center: const Offset(200, 150), width: 30, height: 30),
      ),
      await tester.marked(everything),
    );

    driver.paint.hover(null);
    await tester.pump();
    expect(await tester.marked(everything), 0);
  });
}
