import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import 'skin_driver.dart';
import 'skin_finders.dart';

void main() {
  group('the row of tools', () {
    testWidgets('has a button for each mode, the quality, and both ends', (
      tester,
    ) async {
      await tester.openSkin();
      for (final label in [
        'Cancel',
        'Crop',
        'Adjust',
        'Draw',
        'High quality',
        'Done',
      ]) {
        expect(findPress(label).hitTestable(), findsOneWidget, reason: label);
      }
      expect(tester.getSize(findPress('Cancel')), const Size(44, 44));
      expect(tester.getSize(findPress('Done')), const Size(52, 44));
    });

    testWidgets('has no ends where the host has its own', (tester) async {
      await tester.openSkin(slots: const EditSlots(hasOwnEnd: true));
      expect(findPress('Cancel'), findsNothing);
      expect(findPress('Done'), findsNothing);
      expect(findPress('Adjust').hitTestable(), findsOneWidget);
    });

    testWidgets('marks the modes that changed something', (tester) async {
      final driver = await tester.openSkin();
      bool isMarked(String label) => tester
          .widgetList<EditorGlyphButton>(find.byType(EditorGlyphButton))
          .singleWhere((button) => button.label == label)
          .isAccented;
      expect(isMarked('Crop'), isFalse);
      await tester.goInto(driver, EditTool.frame);
      driver.surface.session.crop.turn();
      await tester.pumpAndSettle();
      driver.surface.accept();
      await tester.pumpAndSettle();
      expect(isMarked('Crop'), isTrue);
      expect(isMarked('Adjust'), isFalse);
    });

    testWidgets('the quality changes with each tap', (tester) async {
      final driver = await tester.openSkin();
      final before = driver.surface.session.settings.value.photoHd;
      await tester.burst('High quality');
      expect(driver.surface.session.settings.value.photoHd, !before);
      expect(find.text(before ? 'SD' : 'HD'), findsOneWidget);
    });

    testWidgets('a crop that is always there has its buttons in it', (
      tester,
    ) async {
      final driver = await tester.openSkin(brief: SkinTester.avatar);
      final crop = driver.surface.session.crop;
      expect(findPress('Crop'), findsNothing);
      expect(findPress('Reset'), findsNothing);
      await tester.burst('Rotate');
      expect(crop.value.geometry!.quarterTurns, isNot(0));
      await tester.tap(findPress('Reset'));
      await tester.pumpAndSettle();
      expect(crop.value.geometry?.quarterTurns ?? 0, 0);
      expect(findPress('Reset'), findsNothing);
    });
  });

  group('the bar of a tool', () {
    testWidgets('a burst on either end leaves the tool, not the editor', (
      tester,
    ) async {
      final driver = await tester.openSkin();
      for (final label in ['Cancel', 'Done']) {
        await tester.goInto(driver, EditTool.adjust);
        await tester.burst(label);
        expect(driver.surface.value.tool, isNull);
        expect(driver.surface.isOver, isFalse);
      }
    });

    testWidgets('the capitals are not read out, and can be switched off', (
      tester,
    ) async {
      final driver = await tester.openSkin();
      await tester.goInto(driver, EditTool.adjust);
      expect(find.text('DONE'), findsOneWidget);
      expect(find.bySemanticsLabel('Done'), findsOneWidget);

      final plain = await tester.openSkin(
        skin: const EditorSkin(
          EditorLook(tokens: EditorTokens(barCapitals: false)),
        ),
      );
      await tester.goInto(plain, EditTool.adjust);
      expect(find.text('Done'), findsOneWidget);
    });
  });

  group('a narrow screen, a large text, and right to left', () {
    for (final (width, text, direction) in [
      (390.0, 1.0, TextDirection.ltr),
      (340.0, 1.0, TextDirection.ltr),
      (320.0, 1.0, TextDirection.rtl),
      (320.0, 2.0, TextDirection.ltr),
      (340.0, 3.0, TextDirection.rtl),
    ]) {
      for (final platform in EditPlatform.values) {
        testWidgets('$width × $text, ${direction.name}, ${platform.name}', (
          tester,
        ) async {
          // An overflow fails the test by itself.
          void expectInside() {
            final screen = Rect.fromLTWH(0, 0, width, 780).inflate(0.01);
            for (final element in find.byType(EditorPress).evaluate()) {
              final box = tester.getRect(find.byWidget(element.widget));
              final label = (element.widget as EditorPress).label;
              expect(
                box.left,
                greaterThanOrEqualTo(screen.left),
                reason: label,
              );
              expect(box.right, lessThanOrEqualTo(screen.right), reason: label);
            }
            EditorTextCheck.expectRooted(tester);
          }

          final driver = await tester.openSkin(
            width: width,
            text: text,
            direction: direction,
            platform: platform,
          );
          expectInside();
          await tester.goInto(driver, EditTool.frame);
          driver.surface.session.crop.mirror();
          await tester.pumpAndSettle();
          expectInside();
          driver.surface.accept();
          await tester.pumpAndSettle();
          await tester.goInto(driver, EditTool.adjust);
          final adjust = driver.surface.session.adjust;
          for (final tab in adjust.sections) {
            adjust.open(tab.first);
            if (tab.contains(AdjustSection.blur)) {
              adjust.pickBlur(RegionalBlurShape.linear);
            }
            await tester.pumpAndSettle();
            expectInside();
          }
        });
      }
    }
  });
}
