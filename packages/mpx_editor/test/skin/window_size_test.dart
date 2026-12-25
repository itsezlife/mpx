import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../shell/surface_driver.dart';
import 'window_driver.dart';

const _tokens = EditorWindowSizeTokens();

void main() {
  double sizeOf(SurfaceDriver driver) =>
      driver.session.session.paint.value.tool.size;
  Rect lineOf(SurfaceDriver driver) {
    final area = driver.surface.canvas!.view.value!.area;
    return Rect.fromLTWH(0, area.center.dy - 116, 40, 232);
  }

  /// Where the knob is painted: its middle and its radius.
  (double, double) knobOf(WidgetTester tester) {
    late (double, double) found;
    expect(
      tester.sizeLine,
      paints
        ..path()
        ..something((method, arguments) {
          if (method != #drawCircle) return false;
          final center = arguments[0] as Offset;
          found = (center.dx, arguments[1] as double);
          return true;
        }),
    );
    return found;
  }

  testWidgets('the line is half in sight at rest, in the middle of the '
      'picture', (tester) async {
    final driver = await tester.openPaint();
    final place = tester.getRect(find.byKey(const ValueKey('size')));
    final area = driver.surface.canvas!.view.value!.area;
    expect(place.left, 0);
    expect(place.height, 232);
    expect(place.center.dy, area.center.dy);
    final (x, radius) = knobOf(tester);
    expect(x, 0);
    expect(radius, closeTo((3.4 + 21.6 * sizeOf(driver)) / 2, 0.01));
  });

  testWidgets('it opens under a pointer near the edge, for its time and its '
      'curve, and goes back from where it is', (tester) async {
    final driver = await tester.openPaint();
    final mouse = await tester.mouse();
    final area = driver.surface.canvas!.view.value!.area;
    // Along the whole picture, not only at the line.
    await mouse.moveTo(Offset(20, area.top + 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final half = 23.5 * Curves.easeOutCirc.transform(0.5);
    expect(knobOf(tester).$1, closeTo(half, 0.01));
    await mouse.moveTo(Offset(60, area.top + 10));
    await tester.pump();
    await tester.pump();
    expect(knobOf(tester).$1, closeTo(half, 0.01));
    // What is left of the way takes that part of the time.
    await tester.pump(Duration(milliseconds: (200 * half / 23.5).ceil() + 1));
    expect(knobOf(tester).$1, 0);
  });

  testWidgets('it stays open over itself, and the picture is not hovered '
      'there', (tester) async {
    final driver = await tester.openPaint();
    final line = lineOf(driver);
    final mouse = await tester.mouse(Offset(10, line.center.dy));
    await tester.pumpAndSettle();
    for (final x in [23.0, 30.0, 23.0, 10.0]) {
      await mouse.moveTo(Offset(x, line.top + 14));
      await tester.pumpAndSettle();
      expect(knobOf(tester).$1, 23.5, reason: 'at $x');
    }
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.basic,
    );
  });

  testWidgets('a press puts the knob at the pointer, a drag takes it along, '
      'past the ends too, in one step', (tester) async {
    final driver = await tester.openPaint();
    final session = driver.session.session;
    session.paint.addShape(PaintShapeKind.rectangle);
    await tester.pumpAndSettle();
    final line = lineOf(driver);
    final mouse = await tester.mouse(Offset(10, line.center.dy));
    await tester.pumpAndSettle();
    const from = 12.5;
    const way = 232 - 2 - from;
    double sizeAt(double y) => 1 - (y - line.top - from) / way;

    await mouse.down(Offset(23, line.top + 100));
    await tester.pump();
    expect(sizeOf(driver), closeTo(sizeAt(line.top + 100), 0.001));
    // It is there at once: the pointer holds it.
    await tester.pump();
    expect(knobOf(tester).$2, closeTo((3.4 + 21.6 * sizeOf(driver)) / 2, 0.01));
    await mouse.moveTo(Offset(300, line.top - 200));
    await tester.pump();
    expect(sizeOf(driver), 1);
    expect(knobOf(tester).$1, 23.5, reason: 'held, it stays open');
    await mouse.moveTo(Offset(300, line.top + 60));
    await tester.pump();
    expect(sizeOf(driver), closeTo(sizeAt(line.top + 60), 0.001));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(knobOf(tester).$1, 0);

    // All of it is one step.
    expect(driver.surface.undo(), isTrue);
    expect(session.paint.value.shape, isNotNull);
  });

  testWidgets('beside the line a press draws', (tester) async {
    final driver = await tester.openPaint();
    final line = lineOf(driver);
    final view = driver.surface.canvas!.view.value!;
    final before = sizeOf(driver);
    final mouse = await tester.mouse(Offset(10, line.bottom - 10));
    await tester.pumpAndSettle();
    await mouse.down(Offset(38, line.bottom - 10));
    await mouse.moveTo(view.result.center);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(sizeOf(driver), before);
    expect(driver.session.session.paint.value.paint, isNotNull);
  });

  testWidgets('while a stroke is drawn the edge opens nothing', (tester) async {
    final driver = await tester.openPaint();
    final center = driver.surface.canvas!.view.value!.result.center;
    final mouse = await tester.mouse(center);
    await mouse.down(center);
    await mouse.moveTo(Offset(10, center.dy));
    await tester.pumpAndSettle();
    expect(knobOf(tester).$1, 0);
    await mouse.up();
    await mouse.moveBy(const Offset(1, 0));
    await tester.pumpAndSettle();
    expect(knobOf(tester).$1, 23.5);
  });

  testWidgets('the knob glides to the size of another brush', (tester) async {
    final driver = await tester.openPaint();
    final paint = driver.session.session.paint..setSize(1);
    await tester.pumpAndSettle();
    expect(knobOf(tester).$2, 12.5);
    paint.setBrush(PaintBrush.marker);
    final to = (3.4 + 21.6 * paint.value.tool.size) / 2;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 70));
    final part = Curves.easeOutCirc.transform(0.5);
    expect(knobOf(tester).$2, closeTo(12.5 + (to - 12.5) * part, 0.01));
    await tester.pumpAndSettle();
    expect(knobOf(tester).$2, closeTo(to, 0.01));
  });

  testWidgets('with less motion it is open and there at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final driver = await tester.openPaint();
    await tester.mouse(Offset(10, lineOf(driver).center.dy));
    await tester.pump();
    expect(knobOf(tester).$1, 23.5);
    driver.session.session.paint.setSize(1);
    await tester.pump();
    await tester.pump();
    expect(knobOf(tester).$2, 12.5);
  });

  testWidgets('taken away under the pointer it keeps the size', (tester) async {
    final driver = await tester.openPaint();
    final line = lineOf(driver);
    final mouse = await tester.mouse(Offset(10, line.center.dy));
    await tester.pumpAndSettle();
    await mouse.down(Offset(23, line.top + 14));
    await tester.pump();
    final size = sizeOf(driver);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(sizeOf(driver), size);
    expect(size, greaterThan(0.9));
  });

  testWidgets('a low window has a shorter one, a very low one none', (
    tester,
  ) async {
    await tester.openPaint(height: 380);
    final place = tester.getRect(find.byKey(const ValueKey('size')));
    expect(place.height, inInclusiveRange(96, 231));
    await tester.openPaint(height: 240);
    expect(find.byKey(const ValueKey('size')), findsNothing);
  });

  testWidgets('a host changes one value of it', (tester) async {
    const preset = EditorLook.$Desktop;
    await tester.openPaint(
      skin: EditorSkin(
        preset.copyWith(
          tokens: preset.tokens.copyWith(
            window: preset.tokens.window.copyWith(
              size: _tokens.copyWith(length: 180),
            ),
          ),
        ),
      ),
    );
    expect(tester.getRect(find.byKey(const ValueKey('size'))).height, 180);
  });
}
