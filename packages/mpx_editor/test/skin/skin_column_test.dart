import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../session/session_driver.dart';
import '../shell/surface_driver.dart';
import 'skin_driver.dart';
import 'skin_finders.dart';

const _column = 360.0;

extension on WidgetTester {
  /// The window gets another width, under whatever fingers are down.
  Future<void> resize(double width) async {
    view.physicalSize = Size(width, view.physicalSize.height);
    await pump();
    await pump();
  }

  Future<void> shortcut(List<LogicalKeyboardKey> keys) async {
    for (final key in keys) {
      await sendKeyDownEvent(key);
    }
    for (final key in keys.reversed) {
      await sendKeyUpEvent(key);
    }
    await pumpAndSettle();
  }
}

const _undo = [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyZ];
const _redo = [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyY];

// A browser's, whose live policy is not that of the tests.
EditPolicy _everywhere(EditPolicy preset) =>
    preset.copyWith(undo: EditUndoScope.everywhere);

void main() {
  Rect area(SurfaceDriver driver) => driver.surface.canvas!.view.value!.area;

  group('the width of the window alone chooses the layout', () {
    for (final platform in EditPlatform.values) {
      testWidgets(platform.name, (tester) async {
        final driver = await tester.openSkin(width: 800, platform: platform);
        await tester.goInto(driver, EditTool.adjust);
        expect(find.byType(EditorColumn), findsNothing);
        expect(area(driver).right, greaterThan(700));

        await tester.resize(801);
        expect(find.byType(EditorColumn), findsOneWidget);
        expect(area(driver).right, lessThanOrEqualTo(801 - _column));

        await tester.resize(800);
        expect(find.byType(EditorColumn), findsNothing);
      });
    }
  });

  testWidgets('the tools stay beside the open one, and lead to each other', (
    tester,
  ) async {
    final driver = await tester.openSkin(width: 1200);
    final surface = driver.surface;
    for (final (label, tool) in [
      ('Crop', EditTool.frame),
      ('Adjust', EditTool.adjust),
      ('Draw', EditTool.brush),
    ]) {
      await tester.burst(label);
      expect(surface.value.tool, tool);
      expect(findPress('Crop').hitTestable(), findsOneWidget);
      expect(
        tester.getRect(findPress(label).first).left,
        greaterThan(1200 - 360),
      );
    }
    await tester.burst('Done');
    expect(surface.value.tool, isNull);
    expect(surface.isOver, isFalse);
  });

  testWidgets('between two tools the picture never passes under the column', (
    tester,
  ) async {
    final driver = await tester.openSkin(width: 1000);
    await tester.goInto(driver, EditTool.adjust);
    driver.surface.enter(EditTool.brush);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final transform = tester.widget<Transform>(
        find
            .ancestor(
              of: find.byType(EditCanvas),
              matching: find.byType(Transform),
            )
            .first,
      );
      final right = MatrixUtils.transformRect(
        transform.transform,
        driver.surface.canvas!.view.value!.result,
      ).right;
      expect(right, lessThanOrEqualTo(1000 - _column + 0.01));
    }
  });

  testWidgets('a wheel over the column scrolls it, not the picture', (
    tester,
  ) async {
    final driver = await tester.openSkin(
      width: 1000,
      height: 420,
      platform: EditPlatform.desktop,
    );
    await tester.goInto(driver, EditTool.brush);
    final pointer = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(const Offset(900, 200));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
    await tester.pumpAndSettle();
    expect(driver.surface.canvas!.view.value!.zoom, 1);
    expect(
      tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(EditorColumn),
              matching: find.byType(Scrollable),
            ),
          )
          .position
          .pixels,
      100,
    );
  });

  group('the host', () {
    testWidgets('has its bars beside the column', (tester) async {
      EditSlot slot(String name) => EditSlot(
        extent: 50,
        builder: (context, surface) => SizedBox(height: 50, child: Text(name)),
      );
      await tester.openSkin(
        width: 1000,
        slots: EditSlots(top: slot('top'), bottom: slot('bottom')),
      );
      for (final name in ['top', 'bottom']) {
        expect(
          tester.getRect(find.text(name)).right,
          lessThanOrEqualTo(1000 - _column),
        );
      }
      expect(tester.getRect(find.text('bottom')).bottom, greaterThan(740));
    });

    testWidgets('may have the ends of its own', (tester) async {
      await tester.openSkin(
        width: 1000,
        slots: const EditSlots(hasOwnEnd: true),
      );
      expect(findPress('Done'), findsNothing);
      expect(findPress('Cancel'), findsNothing);
      await tester.openSkin(
        width: 1000,
        policy: _everywhere,
        slots: const EditSlots(hasOwnEnd: true),
      );
      expect(findPress('Done'), findsNothing);
      expect(findPress('Undo'), findsOneWidget);
    });
  });

  testWidgets('a page that has the row of tools keeps it at rest', (
    tester,
  ) async {
    final driver = await tester.openSkin(width: 1000);
    await tester.pumpWidget(
      MaterialApp(
        home: EditSurface(
          controller: driver.surface,
          skin: const EditorSkin(),
          toolRow: const Center(child: Text('page')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('page')).dx, 500);
    expect(findPress('Crop').hitTestable(), findsNothing);
    expect(findPress('Done').hitTestable(), findsNothing);
    await tester.goInto(driver, EditTool.adjust);
    expect(find.text('page').hitTestable(), findsNothing);
    await tester.burst('Crop');
    expect(driver.surface.value.tool, EditTool.frame);
    driver.surface.accept();
    await tester.pumpAndSettle();
    expect(find.text('page'), findsOneWidget);
    expect(findPress('Crop').hitTestable(), findsNothing);
  });

  group('the crop', () {
    testWidgets('has its ratios and the reset in the open', (tester) async {
      final driver = await tester.openSkin(width: 1000);
      final crop = driver.surface.session.crop;
      await tester.goInto(driver, EditTool.frame);
      await tester.burst('16:9');
      expect(crop.isLockedTo(const CropRatio.of(16, 9)), isTrue);
      await tester.burst('Rotate');
      expect(crop.value.geometry!.quarterTurns, isNot(0));
      await tester.burst('Reset');
      expect(crop.value.reset, CropReset.none);
    });

    testWidgets('that is always there keeps its column at rest', (
      tester,
    ) async {
      final driver = await tester.openSkin(
        width: 1000,
        brief: SkinTester.avatar,
      );
      expect(findPress('Rotate').hitTestable(), findsOneWidget);
      expect(findPress('Done').hitTestable(), findsOneWidget);
      expect(area(driver).right, lessThanOrEqualTo(1000 - _column));
      await tester.burst('Draw');
      expect(driver.surface.value.tool, EditTool.brush);
      await tester.burst('Crop');
      expect(driver.surface.value.isHome, isTrue);
      expect(findPress('Rotate').hitTestable(), findsOneWidget);
      await tester.tap(findPress('Cancel').hitTestable());
      await tester.pumpAndSettle();
      expect(driver.surface.isOver, isTrue);
    });
  });

  testWidgets('the colours have every slider, and tabs over them', (
    tester,
  ) async {
    final driver = await tester.openSkin(width: 1000);
    await tester.goInto(driver, EditTool.adjust);
    final adjust = driver.surface.session.adjust;
    expect(
      find.byType(EditorSlider).hitTestable(),
      findsAtLeastNWidgets(adjust.tools.length),
    );
    await tester.burst('Blur');
    expect(adjust.value.section, AdjustSection.blur);
    await tester.burst('Radial');
    expect(adjust.value.blur?.shape, RegionalBlurShape.radial);
    await tester.burst('Curves');
    await tester.burst('Red');
    expect(adjust.value.channel, CurveChannel.red);
  });

  group('the drawing', () {
    testWidgets('has brushes, colours, the size and shapes in the open', (
      tester,
    ) async {
      final driver = await tester.openSkin(
        width: 1000,
        platform: EditPlatform.desktop,
      );
      await tester.goInto(driver, EditTool.brush);
      final paint = driver.surface.session.paint;
      final actions = EditorDrawActions(driver.surface);
      await tester.burst('Marker');
      expect(paint.value.brush, PaintBrush.marker);

      final slider = find.descendant(
        of: find.byType(EditorColumn),
        matching: find.byType(EditorSlider),
      );
      final box = tester.getRect(slider);
      final mouse = await tester.startGesture(
        Offset(box.left + 120, box.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      final small = actions.size!;
      await mouse.moveBy(const Offset(120, 0));
      await tester.pump();
      expect(actions.size, greaterThan(small + 0.3));
      await mouse.moveBy(const Offset(900, 0));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(actions.size, 1);

      await tester.tap(
        find
            .descendant(
              of: find.byType(ColorLine),
              matching: find.byType(EditorPress),
            )
            .at(3),
      );
      final colour = actions.colour;
      expect(driver.surface.palette.value.colors, contains(colour));

      await tester.ensureVisible(findPress('Star'));
      await tester.burst('Star');
      expect(actions.shape, PaintShapeKind.star);
    });

    testWidgets('a text is typed on while the column sets its look', (
      tester,
    ) async {
      final driver = await tester.openSkin(
        width: 1000,
        platform: EditPlatform.desktop,
      );
      final entities = driver.surface.session.entities;
      await tester.goInto(driver, EditTool.brush);
      await tester.tap(findPress('Text'));
      await tester.pumpAndSettle();
      expect(entities.value.phase, isA<EntitiesPhase$Editing>());
      tester.testTextInput.enterText('Hello');
      await tester.pump();
      for (final label in ['End', 'Framed', 'Serif']) {
        await tester.ensureVisible(findPress(label));
        await tester.pumpAndSettle();
        await tester.tap(findPress(label), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
      }
      expect(entities.value.phase, isA<EntitiesPhase$Editing>());
      expect(find.byType(EditableText), findsOneWidget);
      final text = entities.selected! as EditEntity$Text;
      expect(text.align, EntityTextAlign.end);
      expect(text.style, EntityTextStyle.framed);
      expect(tester.testTextInput.isVisible, isTrue);
    });
  });

  group('a window that crosses the boundary loses nothing', () {
    for (final (from, to) in [(1000.0, 600.0), (600.0, 1000.0)]) {
      final way = from > to ? 'narrower' : 'wider';
      testWidgets('of a stroke, $way', (tester) async {
        final driver = await tester.openSkin(
          width: from,
          platform: EditPlatform.desktop,
        );
        await tester.goInto(driver, EditTool.brush);
        final center = area(driver).center;
        final mouse = await tester.startGesture(
          center,
          kind: PointerDeviceKind.mouse,
        );
        await mouse.moveBy(const Offset(40, 20));
        await mouse.moveBy(const Offset(40, 20));
        await tester.pump();
        await tester.resize(to);
        await mouse.moveBy(const Offset(10, 10));
        await mouse.up();
        await tester.pumpAndSettle();
        final session = driver.surface.session;
        expect(session.paint.value.paint!.items, hasLength(1));
        expect(driver.surface.value.tool, EditTool.brush);
        driver.surface.undo();
        expect(session.paint.value.paint, isNull);
      });

      testWidgets('of a typed text, $way', (tester) async {
        final driver = await tester.openSkin(
          width: from,
          platform: EditPlatform.desktop,
        );
        await tester.goInto(driver, EditTool.brush);
        await tester.tap(findPress('Text'));
        await tester.pumpAndSettle();
        tester.testTextInput.enterText('Hel');
        await tester.pump();
        await tester.resize(to);
        await tester.pumpAndSettle();
        final entities = driver.surface.session.entities;
        expect(entities.value.phase, isA<EntitiesPhase$Editing>());
        final field = tester.state<EditableTextState>(
          find.byType(EditableText),
        );
        expect(field.widget.focusNode.hasFocus, isTrue);
        expect(field.textEditingValue.text, 'Hel');
        tester.testTextInput.enterText('Hello');
        await tester.pump();
        expect(field.textEditingValue.text, 'Hello');
        await tester.shortcut([LogicalKeyboardKey.escape]);
        expect(driver.surface.value.tool, isNotNull);
      });

      testWidgets('of a crop, $way', (tester) async {
        final driver = await tester.openSkin(
          width: from,
          platform: EditPlatform.desktop,
        );
        await tester.goInto(driver, EditTool.frame);
        final crop = driver.surface.session.crop;
        final frame = crop.scene.value!.frame;
        final mouse = await tester.startGesture(
          frame.topLeft,
          kind: PointerDeviceKind.mouse,
        );
        await mouse.moveBy(Offset(frame.width / 4, frame.height / 4));
        await mouse.moveBy(const Offset(4, 4));
        await tester.pump();
        await tester.resize(to);
        await mouse.up();
        await tester.pumpAndSettle();
        // Of the 80 pixels there are.
        expect(crop.value.geometry!.size.width, lessThan(70));
        expect(crop.value.phase, const CropPhase$Idle());
        // The next one is taken.
        await tester.tap(findPress('Rotate'));
        await tester.pumpAndSettle();
        expect(crop.value.geometry!.quarterTurns, isNot(0));
      });

      testWidgets('of the wheel, $way', (tester) async {
        final driver = await tester.openSkin(
          width: from,
          platform: EditPlatform.desktop,
        );
        await tester.goInto(driver, EditTool.frame);
        final crop = driver.surface.session.crop;
        final wheel = await tester.startGesture(
          tester.getCenter(find.byType(EditorCropWheel)),
        );
        await wheel.moveBy(const Offset(-40, 0));
        await wheel.moveBy(const Offset(-20, 0));
        await tester.pump();
        final angle = crop.value.angle.degrees;
        expect(angle, isNot(0));
        await tester.resize(to);
        await wheel.up();
        await tester.pumpAndSettle();
        expect(crop.value.angle.degrees, closeTo(angle, 0.01));
        expect(crop.value.phase, const CropPhase$Idle());
      });

      testWidgets('of a slider, $way', (tester) async {
        final driver = await tester.openSkin(
          width: from,
          platform: EditPlatform.desktop,
        );
        await tester.goInto(driver, EditTool.adjust);
        final adjust = driver.surface.session.adjust;
        final slider = find.byType(EditorSlider).first;
        final box = tester.getRect(slider);
        final mouse = await tester.startGesture(
          Offset(box.left + box.width * 0.6, box.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await mouse.moveBy(const Offset(40, 0));
        await tester.pump();
        final part = adjust.value.part;
        expect(part, isNotNull);
        await tester.resize(to);
        await mouse.up();
        await tester.pumpAndSettle();
        expect(adjust.value.part, part);
        // It holds nothing: another section is taken.
        adjust.open(AdjustSection.curves);
        expect(adjust.value.section, AdjustSection.curves);
        expect(driver.surface.accept(), isTrue);
      });
    }

    testWidgets('of the list of ratios', (tester) async {
      final driver = await tester.openSkin(width: 600);
      await tester.goInto(driver, EditTool.frame);
      await tester.tap(findPress('Aspect ratio'));
      await tester.pumpAndSettle();
      await tester.resize(1000);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(EditorButton),
          matching: find.text('16:9'),
        ),
      );
      await tester.pumpAndSettle();
      final crop = driver.surface.session.crop;
      expect(crop.isLockedTo(const CropRatio.of(16, 9)), isTrue);
    });

    testWidgets('of the size of the brush', (tester) async {
      final driver = await tester.openSkin(width: 1000);
      await tester.goInto(driver, EditTool.brush);
      final actions = EditorDrawActions(driver.surface);
      final box = tester.getRect(find.byType(EditorSlider));
      final mouse = await tester.startGesture(
        Offset(box.left + 130, box.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(60, 0));
      await tester.pump();
      final size = actions.size;
      await tester.resize(600);
      await mouse.up();
      await tester.pumpAndSettle();
      expect(actions.size, size);
    });
  });

  group('the input class decides on hover, not the width', () {
    testWidgets('a wide tablet has the column and no ring', (tester) async {
      final driver = await tester.openSkin(width: 1200);
      expect(driver.surface.policy.environment.input, EditInputClass.touch);
      await tester.goInto(driver, EditTool.brush);
      await tester.tapAt(area(driver).center);
      await tester.pumpAndSettle();
      final paint = driver.surface.session.paint;
      expect(paint.value.paint!.items, hasLength(1));
      expect(paint.brushMark.value, isNull);
    });

    testWidgets('a narrow window under a mouse has the ring', (tester) async {
      final driver = await tester.openSkin(platform: EditPlatform.desktop);
      await tester.goInto(driver, EditTool.brush);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(area(driver).center);
      await tester.pump();
      final paint = driver.surface.session.paint;
      expect(paint.brushMark.value!.center, area(driver).center);
      await mouse.moveTo(const Offset(200, 770));
      await tester.pump();
      expect(paint.brushMark.value, isNull);
    });
  });

  group('keys', () {
    Future<SurfaceDriver> drawn(
      WidgetTester tester,
      EditPlatform platform,
    ) async {
      final driver = await tester.openSkin(
        width: 1000,
        platform: platform,
        policy: platform == EditPlatform.web ? _everywhere : null,
      );
      await tester.goInto(driver, EditTool.brush);
      await tester.tapAt(area(driver).center);
      await tester.pumpAndSettle();
      expect(driver.surface.session.paint.value.paint, isNotNull);
      return driver;
    }

    testWidgets('take steps back and forth where undo is offered', (
      tester,
    ) async {
      for (final (platform, everywhere) in [
        (EditPlatform.web, true),
        (EditPlatform.desktop, false),
      ]) {
        final driver = await drawn(tester, platform);
        final paint = driver.surface.session.paint;
        await tester.shortcut(_undo);
        expect(paint.value.paint, isNull, reason: platform.name);
        await tester.shortcut(_redo);
        expect(paint.value.paint, isNotNull, reason: platform.name);
        driver.surface.accept();
        await tester.pumpAndSettle();
        await tester.shortcut(_undo);
        expect(
          driver.surface.session.recipe.value!.paint,
          everywhere ? isNull : isNotNull,
          reason: platform.name,
        );
      }
    });

    testWidgets('are the text’s own while it is typed', (tester) async {
      final driver = await drawn(tester, EditPlatform.web);
      final session = driver.surface.session;
      await tester.tap(findPress('Text'));
      await tester.pumpAndSettle();
      tester.testTextInput.enterText('Hello');
      await tester.pump(const Duration(seconds: 1));
      await tester.shortcut(_undo);
      await tester.shortcut(_undo);
      expect(session.entities.value.phase, isA<EntitiesPhase$Editing>());
      expect(session.recipe.value!.paint, isNotNull);
    });

    testWidgets('do nothing under a question', (tester) async {
      final driver = await drawn(tester, EditPlatform.web);
      driver.surface.popups.askDiscard(EditDiscardReason.tool).ignore();
      await tester.pumpAndSettle();
      await tester.shortcut(_undo);
      expect(driver.surface.session.paint.value.paint, isNotNull);
      await tester.shortcut([LogicalKeyboardKey.escape]);
      expect(driver.surface.popups.value, isNull);
      expect(driver.surface.value.tool, EditTool.brush);
    });

    testWidgets('and the buttons at the foot do the same', (tester) async {
      final driver = await drawn(tester, EditPlatform.desktop);
      final paint = driver.surface.session.paint;
      await tester.burst('Undo');
      expect(paint.value.paint, isNull);
      await tester.burst('Redo');
      expect(paint.value.paint, isNotNull);
    });
  });

  group('every size, a large text, and right to left', () {
    for (final (width, height, text, direction) in [
      (801.0, 780.0, 1.0, TextDirection.ltr),
      (801.0, 400.0, 1.0, TextDirection.rtl),
      (1000.0, 320.0, 2.0, TextDirection.ltr),
      (1600.0, 1000.0, 3.0, TextDirection.rtl),
    ]) {
      testWidgets('$width × $height × $text, ${direction.name}', (
        tester,
      ) async {
        // An overflow fails the test by itself.
        void expectInside() {
          for (final element in find.byType(EditorPress).evaluate()) {
            final press = element.widget as EditorPress;
            final box = tester.getRect(find.byWidget(press));
            expect(
              box.left,
              greaterThanOrEqualTo(width - _column - 0.01),
              reason: press.label,
            );
            expect(
              box.right,
              lessThanOrEqualTo(width + 0.01),
              reason: press.label,
            );
          }
          EditorTextCheck.expectRooted(tester);
        }

        final driver = await tester.openSkin(
          width: width,
          height: height,
          text: text,
          direction: direction,
          policy: _everywhere,
          slots: EditSlots(pickEntity: (_) async => null),
          brief: const EditBrief(
            tools: {
              ...SessionDriver.photoTools,
              EditTool.blur,
              EditTool.curves,
            },
            hdOutput: OutputSpec(),
          ),
        );
        expectInside();
        for (final tool in [
          EditTool.frame,
          EditTool.adjust,
          EditTool.blur,
          EditTool.curves,
          EditTool.brush,
          EditTool.text,
          EditTool.stickers,
        ]) {
          await tester.goInto(driver, tool);
          expectInside();
        }
      });
    }
  });
}
