import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'skin_driver.dart';
import 'skin_finders.dart';

void main() {
  testWidgets('a burst on the turn or the mirror is one of it', (tester) async {
    final driver = await tester.openSkin();
    await tester.goInto(driver, EditTool.frame);
    final crop = driver.surface.session.crop;
    await tester.burst('Mirror');
    expect(crop.value.geometry!.mirrored, isTrue);
    await tester.burst('Rotate');
    expect(crop.value.geometry!.quarterTurns, anyOf(1, 3));
  });

  testWidgets('the reset is there while there is something to put back', (
    tester,
  ) async {
    final driver = await tester.openSkin();
    await tester.goInto(driver, EditTool.frame);
    expect(findPress('Reset'), findsNothing);
    driver.surface.session.crop.mirror();
    await tester.pumpAndSettle();
    await tester.burst('Reset');
    expect(findPress('Reset'), findsNothing);
    expect(driver.surface.session.crop.value.reset, CropReset.none);
  });

  testWidgets('a burst on the ratios opens one list, a burst in it picks one', (
    tester,
  ) async {
    final driver = await tester.openSkin(platform: EditPlatform.iOS);
    await tester.goInto(driver, EditTool.frame);
    final crop = driver.surface.session.crop;
    await tester.burst('Aspect ratio');
    expect(findPress('Square'), findsOneWidget);
    await tester.burst('Square');
    expect(findPress('Square'), findsNothing);
    expect(driver.surface.value.tool, EditTool.frame);
    expect(crop.value.ratio, EditRatio(1, 1));
    // The same button lets go of it.
    await tester.tap(findPress('Aspect ratio'));
    await tester.pumpAndSettle();
    expect(crop.value.ratio, isNull);
  });

  for (final direction in TextDirection.values) {
    testWidgets('the wheel turns with the finger, ${direction.name}', (
      tester,
    ) async {
      final haptics = tester.haptics();
      final driver = await tester.openSkin(direction: direction);
      await tester.goInto(driver, EditTool.frame);
      final crop = driver.surface.session.crop;
      final wheel = tester.getCenter(find.byType(EditorCropWheel));
      await tester.dragFrom(wheel, const Offset(-60, 0));
      await tester.pumpAndSettle();
      expect(crop.value.angle.degrees, greaterThan(2));
      expect(haptics, contains('HapticFeedbackType.selectionClick'));
      await tester.dragFrom(wheel, const Offset(120, 0));
      await tester.pumpAndSettle();
      expect(crop.value.angle.degrees, lessThan(-2));
    });
  }

  testWidgets('a screen reader turns the wheel by a degree', (tester) async {
    final handle = tester.ensureSemantics();
    final driver = await tester.openSkin();
    await tester.goInto(driver, EditTool.frame);
    final crop = driver.surface.session.crop
      ..setAngle(EditAngle.degrees(-0.04));
    await tester.pumpAndSettle();
    final node = find.semantics.byLabel(const EditorLabels().wheel);
    expect(node.evaluate().single.value, '0.0°');
    tester.semantics.increase(node);
    await tester.pumpAndSettle();
    expect(crop.value.angle.degrees, closeTo(0.96, 0.01));
    handle.dispose();
  });
}
