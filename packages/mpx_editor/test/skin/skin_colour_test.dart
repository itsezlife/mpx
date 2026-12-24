import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'skin_driver.dart';

void main() {
  Finder row(String label) => find.byWidgetPredicate(
    (widget) => widget is EditorSlider && widget.label == label,
  );

  // The thumb of a row, read from what it draws.
  Offset thumb(WidgetTester tester, String label) {
    final paint = find.descendant(
      of: row(label),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint && widget.painter is EditorSliderPainter,
      ),
    );
    final painter =
        tester.widget<CustomPaint>(paint).painter! as EditorSliderPainter;
    final box = tester.getRect(paint);
    return Offset(box.left + painter.thumb, box.center.dy);
  }

  for (final direction in TextDirection.values) {
    testWidgets('a slider follows its thumb, ${direction.name}', (
      tester,
    ) async {
      final driver = await tester.openSkin(direction: direction);
      await tester.goInto(driver, EditTool.adjust);
      final adjust = driver.surface.session.adjust;
      const slider = AdjustSlider.tool(AdjustTool.exposure);
      final forward = direction == TextDirection.ltr ? 1.0 : -1.0;
      final gesture = await tester.startGesture(thumb(tester, 'Exposure'));
      await gesture.moveBy(Offset(30 * forward, 0));
      await tester.pump();
      final held = adjust.numberOf(slider);
      expect(held, greaterThan(10));
      // The number stands where the name was.
      expect(find.text('+$held'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect(adjust.numberOf(slider), held);
    });
  }

  testWidgets('a finger on a thumb holds the list, beside it scrolls it', (
    tester,
  ) async {
    final driver = await tester.openSkin();
    await tester.goInto(driver, EditTool.adjust);
    double top() => tester.getTopLeft(row('Exposure')).dy;
    final rest = top();
    await tester.dragFrom(thumb(tester, 'Exposure'), const Offset(0, -60));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(top(), rest);
    await tester.dragFrom(
      thumb(tester, 'Exposure') + const Offset(60, 0),
      const Offset(0, -30),
    );
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(top(), lessThan(rest));
  });

  testWidgets('a second finger does not move a slider that is held', (
    tester,
  ) async {
    final driver = await tester.openSkin();
    await tester.goInto(driver, EditTool.adjust);
    final adjust = driver.surface.session.adjust;
    const slider = AdjustSlider.tool(AdjustTool.exposure);
    final place = thumb(tester, 'Exposure');
    final first = await tester.startGesture(place, pointer: 11);
    await first.moveBy(const Offset(30, 0));
    await tester.pump();
    final held = adjust.numberOf(slider);
    final second = await tester.startGesture(
      thumb(tester, 'Exposure'),
      pointer: 12,
    );
    await second.moveBy(const Offset(-60, 0));
    await second.up();
    await tester.pump();
    expect(adjust.numberOf(slider), held);
    await first.moveBy(const Offset(20, 0));
    await tester.pump();
    expect(adjust.numberOf(slider), greaterThan(held));
    await first.up();
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('a mouse takes a slider where the policy lets it', (
    tester,
  ) async {
    final driver = await tester.openSkin(platform: EditPlatform.macOS);
    await tester.goInto(driver, EditTool.adjust);
    final adjust = driver.surface.session.adjust;
    const slider = AdjustSlider.tool(AdjustTool.exposure);
    final gesture = await tester.startGesture(
      thumb(tester, 'Exposure'),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(25, 0));
    await gesture.up();
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(adjust.numberOf(slider), greaterThan(0));
  });

  testWidgets('a screen reader moves a slider by a tenth, as one step', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final driver = await tester.openSkin();
    await tester.goInto(driver, EditTool.adjust);
    final node = find.semantics.byLabel('Exposure');
    expect(node.evaluate().single.increasedValue, '10');
    tester.semantics.increase(node);
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(node.evaluate().single.value, '10');
    handle.dispose();
  });

  testWidgets('a burst on a tab, a tint, a blur or a channel chooses it', (
    tester,
  ) async {
    final driver = await tester.openSkin(platform: EditPlatform.iOS);
    await tester.goInto(driver, EditTool.adjust);
    final adjust = driver.surface.session.adjust;
    await tester.burst('Tints');
    expect(adjust.value.section, AdjustSection.tints);
    expect(row('Intensity'), findsNothing);
    final red = find.byWidgetPredicate(
      (widget) => widget is EditorPress && widget.label.startsWith('Shadows,'),
    );
    await tester.tap(red.at(1));
    await tester.tap(red.at(1));
    await tester.pumpAndSettle();
    expect(adjust.value.tints.keys, [AdjustTintRange.shadows]);
    expect(row('Intensity'), findsOneWidget);
    await tester.tap(red.first);
    await tester.pumpAndSettle();
    expect(adjust.value.tints, isEmpty);

    await tester.burst('Blur');
    await tester.burst('Radial');
    expect(adjust.value.blur!.shape, RegionalBlurShape.radial);
    expect(row('Intensity'), findsOneWidget);
    await tester.burst('Off');
    expect(adjust.value.blur, isNull);

    await tester.burst('Curves');
    await tester.burst('Green');
    expect(adjust.value.channel, CurveChannel.green);
  });

  testWidgets('no name of the code is on the screen', (tester) async {
    const labels = EditorLabels();
    for (final platform in EditPlatform.values) {
      final driver = await tester.openSkin(platform: platform);
      await tester.goInto(driver, EditTool.adjust);
      final names = {
        for (final tool in driver.surface.session.adjust.tools) tool.name,
      };
      final shown = tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data);
      expect(names.intersection(shown.toSet()), isEmpty);
    }
    expect({
      for (final tool in AdjustTool.values) labels.nameOfAdjust(tool),
    }, hasLength(AdjustTool.values.length));
  });

  testWidgets('the web calls the exposure brightness', (tester) async {
    final driver = await tester.openSkin(platform: EditPlatform.web);
    await tester.goInto(driver, EditTool.adjust);
    expect(row('Brightness'), findsOneWidget);
    expect(row('Exposure'), findsNothing);
  });
}
