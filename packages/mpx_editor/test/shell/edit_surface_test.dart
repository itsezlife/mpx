import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../session/session_driver.dart';
import '../skin/skin_finders.dart';
import 'surface_driver.dart';

const _screen = Size(400, 800);
const _shot = ValueKey('shot');

/// Shows a surface as a host of shape 3 does, over the whole screen and with
/// no text style around it.
extension on WidgetTester {
  Future<SurfaceDriver> open({
    EditSlots slots = const EditSlots(),
    EditBrief brief = const EditBrief(tools: SessionDriver.photoTools),
    EditPlatform platform = EditPlatform.android,
    bool disableAnimations = false,
  }) async {
    view
      ..physicalSize = _screen
      ..devicePixelRatio = 1;
    addTearDown(view.reset);
    final driver = (await runAsync(
      () => SurfaceDriver.open(slots: slots, brief: brief, platform: platform),
    ))!;
    await show(driver.surface, disableAnimations: disableAnimations);
    return driver;
  }

  Future<void> show(
    EditSurfaceController surface, {
    bool disableAnimations = false,
    Widget? toolRow,
    Duration coverDelay = Duration.zero,
  }) async {
    await pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: disableAnimations),
          child: child!,
        ),
        home: EditorTextCheck.unrooted(
          RepaintBoundary(
            key: _shot,
            child: EditSurface(
              controller: surface,
              skin: const EditorSkin(),
              toolRow: toolRow,
              coverDelay: coverDelay,
            ),
          ),
        ),
      ),
    );
    await pump();
  }

  /// Taps the button [label] of a bar, scrolled to: the test's font is wide.
  Future<void> tapWord(String label) async {
    final button = findPress(label);
    await ensureVisible(button);
    await pump();
    await tap(button.hitTestable());
  }

  Future<PixelImage> shot() async {
    final boundary = renderObject<RenderRepaintBoundary>(find.byKey(_shot));
    return (await runAsync(() async {
      final image = await boundary.toImage();
      try {
        return await PixelImage.read(image);
      } finally {
        image.dispose();
      }
    }))!;
  }

  /// The box of what is neither the background nor a bar: the four quarters'
  /// own colours along the two middle lines.
  Future<Rect> picture() async {
    final image = await shot();
    bool isPicture(int x, int y) {
      final at = (y * image.size.width + x) * 4;
      return image.rgba.getRange(at, at + 3).any((value) => value > 150);
    }

    final (x, y) = (_screen.width ~/ 2 - 20, _screen.height ~/ 2 - 8);
    var (left, right, top, bottom) = (x, x, y, y);
    while (left > 0 && isPicture(left - 1, y)) {
      left--;
    }
    while (right < _screen.width - 1 && isPicture(right + 1, y)) {
      right++;
    }
    while (top > 0 && isPicture(x, top - 1)) {
      top--;
    }
    while (bottom < _screen.height - 1 && isPicture(x, bottom + 1)) {
      bottom++;
    }
    return Rect.fromLTRB(left + 0.0, top + 0.0, right + 1.0, bottom + 1.0);
  }
}

void main() {
  testWidgets('in and out of a tool by its buttons, a burst counts as one', (
    tester,
  ) async {
    final SurfaceDriver(:surface) = await tester.open();
    final draw = findPress('Draw');
    await tester.tapWord('Draw');
    await tester.tap(draw);
    await tester.tap(findPress('Adjust'));
    await tester.pumpAndSettle();
    expect(surface.value.tool, EditTool.brush);
    expect(findPress('Done').hitTestable(), findsOneWidget);
    expect(
      find.byType(EditorToolRow).hitTestable(),
      findsNothing,
      reason: 'the row of tools is away',
    );

    await tester.tap(findPress('Done').hitTestable());
    await tester.tap(findPress('Cancel').hitTestable());
    await tester.pumpAndSettle();
    expect(surface.value.tool, isNull);
    expect(surface.isOver, isFalse);
    expect(findPress('Cancel').hitTestable(), findsOneWidget);
  });

  testWidgets('a stroke is drawn with a finger and stays after Done', (
    tester,
  ) async {
    final driver = await tester.open();
    await tester.tapWord('Draw');
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(150, 330), const Offset(80, 40));
    await tester.pumpAndSettle();
    await tester.tap(findPress('Done').hitTestable());
    await tester.pumpAndSettle();
    expect(driver.session.items, 1);
  });

  group('the picture', () {
    testWidgets('goes into the frame of the crop and back in one move', (
      tester,
    ) async {
      final SurfaceDriver(:surface) = await tester.open();
      Rect? frame() => surface.session.crop.scene.value?.frame;
      final rest = await tester.picture();
      expect(rest, const Rect.fromLTRB(0, 250, 400, 550));

      surface.enter(EditTool.frame);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final widths = <double>[];
      for (var i = 0; i < 12; i++) {
        widths.add((await tester.picture()).width);
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(widths.first, closeTo(rest.width, 1));
      for (final (index, width) in widths.indexed.skip(1)) {
        expect(width, lessThanOrEqualTo(widths[index - 1] + 1));
      }
      expect(surface.value.isResting, isTrue);
      expect(widths.last, closeTo(frame()!.width, 8));

      surface.accept();
      await tester.pumpAndSettle();
      expect(await tester.picture(), rest);
    });

    testWidgets('without motion it is there in the next frame', (tester) async {
      final SurfaceDriver(:surface) = await tester.open(
        disableAnimations: true,
      );
      surface.enter(EditTool.brush);
      await tester.pump();
      expect(surface.value.isResting, isTrue);
      expect(surface.panel.value, 1);
    });

    testWidgets('takes no fingers on the way', (tester) async {
      final driver = await tester.open();
      driver.surface.enter(EditTool.brush);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(driver.surface.value.phase, EditSurfacePhase.arriving);
      await tester.dragFrom(const Offset(150, 380), const Offset(80, 40));
      await tester.pumpAndSettle();
      expect(driver.session.items, 0);
    });

    testWidgets('stays over the keyboard while a text is typed', (
      tester,
    ) async {
      final SurfaceDriver(:surface) = await tester.open();
      surface.enter(EditTool.text);
      await tester.pumpAndSettle();
      surface.session.entities.addText();
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      final area = surface.canvas!.view.value!.area;
      expect(area.bottom, 800 - 300 - 48 - 64);
      expect(
        tester.getRect(find.byType(EditableText)).bottom,
        lessThan(area.bottom + 1),
      );
      expect(findPress('Done').hitTestable(), findsOneWidget);
    });
  });

  group("the host's bars", () {
    EditSlots slots({VoidCallback? onTitle}) => EditSlots(
      top: EditSlot(
        extent: 56,
        builder: (context, surface) =>
            TextButton(onPressed: onTitle, child: const Text('Title')),
      ),
      bottom: EditSlot(
        extent: 48,
        builder: (context, surface) => const TextField(key: ValueKey('cap')),
      ),
    );
    final caption = find.byKey(const ValueKey('cap'));

    testWidgets('are away in a tool, and the caption keeps its text', (
      tester,
    ) async {
      final driver = await tester.open(slots: slots());
      await tester.enterText(caption, 'Hello');
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pump();
      driver.surface.enter(EditTool.brush);
      await tester.pumpAndSettle();
      expect(find.text('Title').hitTestable(), findsNothing);
      expect(caption.hitTestable(), findsNothing);
      driver.surface.accept();
      await tester.pumpAndSettle();
      expect(find.text('Title').hitTestable(), findsOneWidget);
      expect(find.text('Hello').hitTestable(), findsOneWidget);
    });

    testWidgets('a focused caption refuses the tools; a button does not', (
      tester,
    ) async {
      final SurfaceDriver(:surface) = await tester.open(
        slots: slots(onTitle: () {}),
      );
      await tester.showKeyboard(caption);
      await tester.pump();
      expect(surface.isTyping, isTrue);
      await tester.tapWord('Draw');
      await tester.pumpAndSettle();
      expect(surface.value.tool, isNull);

      Focus.of(tester.element(find.text('Title'))).requestFocus();
      await tester.pump();
      expect(surface.isTyping, isFalse);
      await tester.tapWord('Draw');
      await tester.pumpAndSettle();
      expect(surface.value.tool, EditTool.brush);
    });

    testWidgets('leaving a tool gives no keyboard back', (tester) async {
      final SurfaceDriver(:surface) = await tester.open(slots: slots());
      await tester.showKeyboard(caption);
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pump();
      surface.enter(EditTool.brush);
      await tester.pumpAndSettle();
      surface.accept();
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('with buttons of their own the row has none', (tester) async {
      await tester.open(slots: const EditSlots(hasOwnEnd: true));
      expect(findPress('Cancel'), findsNothing);
      expect(findPress('Done'), findsNothing);
      expect(findPress('Draw'), findsOneWidget);
    });

    testWidgets('a frame that is always there keeps clear of them', (
      tester,
    ) async {
      final SurfaceDriver(:surface) = await tester.open(
        slots: slots(),
        brief: const EditBrief(
          tools: SessionDriver.photoTools,
          frame: CropFrame.locked(ratio: 0.2),
        ),
      );
      final frame = surface.session.crop.scene.value!.frame;
      expect(frame.top, greaterThanOrEqualTo(56));
      expect(frame.bottom, lessThanOrEqualTo(800 - 48 - 48));
    });
  });

  group('what comes over it', () {
    Future<SurfaceDriver> asking(WidgetTester tester) async {
      final driver = await tester.open();
      driver.surface.enter(EditTool.brush);
      await tester.pumpAndSettle();
      driver.session.addShape();
      await tester.pump();
      await tester.tap(findPress('Cancel').hitTestable());
      await tester.pump();
      return driver;
    }

    testWidgets('a prompt lies on the surface, and only it is touched', (
      tester,
    ) async {
      final driver = await asking(tester);
      final prompt = find.byType(EditorPrompt);
      expect(
        find.ancestor(of: prompt, matching: find.byType(EditSurface)),
        findsOneWidget,
      );
      EditorTextCheck.expectRooted(tester);
      expect(findPress('Done').hitTestable(), findsNothing);

      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(prompt, findsNothing);
      expect(driver.surface.value.tool, EditTool.brush);
    });

    testWidgets('its two answers', (tester) async {
      final driver = await asking(tester);
      final buttons = find.descendant(
        of: find.byType(EditorPrompt),
        matching: find.byType(EditorButton),
      );
      await tester.tap(buttons.first);
      await tester.pumpAndSettle();
      expect(driver.surface.value.tool, EditTool.brush);

      await tester.tap(findPress('Cancel').hitTestable());
      await tester.pump();
      await tester.tap(buttons.last);
      await tester.pumpAndSettle();
      expect(driver.surface.value.tool, isNull);
      expect(driver.session.items, 0);
    });

    testWidgets("a host's own question is asked over the surface, once", (
      tester,
    ) async {
      final asked = <EditDiscardReason>[];
      final driver = await tester.open(
        slots: EditSlots(
          confirmDiscard: (context, reason) async {
            asked.add(reason);
            return await showDialog<bool>(
                  context: context,
                  builder: (context) => Center(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      child: const Text('Drop it'),
                    ),
                  ),
                ) ??
                false;
          },
        ),
      );
      final SurfaceDriver(:surface) = driver;
      surface.enter(EditTool.brush);
      await tester.pumpAndSettle();
      driver.session.addShape();

      expect(surface.cancel(), isTrue);
      expect(surface.cancel(), isFalse);
      expect(surface.accept(), isFalse);
      await tester.pumpAndSettle();
      expect(asked, [EditDiscardReason.tool]);
      expect(find.byType(EditorPrompt), findsNothing);

      // Beside it: the user stays, and may be asked again.
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(surface.value.tool, EditTool.brush);
      expect(surface.cancel(), isTrue);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Drop it'));
      await tester.pumpAndSettle();
      expect(surface.value.tool, isNull);
      expect(driver.session.items, 0);
    });

    testWidgets('a popup of anyone: rooted, over the surface, dismissed', (
      tester,
    ) async {
      final SurfaceDriver(:surface) = await tester.open();
      final answer = surface.popups.show<int>(
        (context, close) => Center(
          child: TextButton(
            onPressed: () => close(3),
            child: const Text('Three'),
          ),
        ),
      );
      await tester.pump();
      EditorTextCheck.expectRooted(tester);
      await tester.tap(find.text('Three'));
      await tester.pump();
      expect(await answer, 3);
      // It fades, and is not there for anyone meanwhile.
      expect(find.text('Three').hitTestable(), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('Three'), findsNothing);
    });

    testWidgets('a popup takes the keyboard and does not give it back', (
      tester,
    ) async {
      final SurfaceDriver(:surface) = await tester.open(
        slots: EditSlots(
          bottom: EditSlot(extent: 48, builder: (_, _) => const TextField()),
        ),
      );
      await tester.showKeyboard(find.byType(TextField));
      unawaited(surface.popups.show<int>((_, _) => const Text('Up')));
      await tester.pump();
      await tester.pump();
      expect(tester.testTextInput.isVisible, isFalse);
      surface.popups.close();
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);
      expect(surface.isTyping, isFalse);
    });

    testWidgets('a notice lies on the surface, over its bars', (tester) async {
      final SurfaceDriver(:surface) = await tester.open();
      surface.tell(const EditNotice$PaintFull());
      await tester.pumpAndSettle();
      final notice = find.byType(EditorNotice);
      expect(
        find.ancestor(of: notice, matching: find.byType(EditSurface)),
        findsOneWidget,
      );
      EditorTextCheck.expectRooted(tester);
      expect(
        tester.getRect(notice).bottom,
        lessThan(tester.getRect(find.byType(EditorToolRow)).top),
      );
      await tester.pump(EditSurfaceController.noticeTime);
      await tester.pumpAndSettle();
      expect(notice, findsNothing);
    });

    testWidgets('its cover while it finishes, with a way back', (tester) async {
      final driver = await tester.open();
      driver.session.addShape();
      driver.session.pixels.hold = true;
      await tester.pump();
      await tester.tap(findPress('Done'));
      await tester.pump();
      expect(findPress('Draw').hitTestable(), findsNothing);
      EditorTextCheck.expectRooted(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(EditorCover),
          matching: findPress('Cancel'),
        ),
      );
      await tester.pump();
      expect(driver.surface.session.value, isA<EditSessionState$Editing>());
      expect(findPress('Done').hitTestable(), findsOneWidget);
    });

    testWidgets("a page's own row, and a cover only for a long finish", (
      tester,
    ) async {
      final driver = await tester.open();
      await tester.show(
        driver.surface,
        toolRow: const Text('own row'),
        coverDelay: const Duration(milliseconds: 300),
      );
      expect(find.byType(EditorToolRow), findsNothing);
      expect(find.text('own row'), findsOneWidget);
      driver.session.addShape();
      driver.session.pixels.hold = true;
      expect(driver.surface.done(), isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(EditorCover), findsNothing);
      expect(find.text('own row').hitTestable(), findsNothing);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(EditorCover), findsOneWidget);
      expect(driver.surface.back(), isTrue);
      await tester.pump();
    });

    testWidgets('its cover over an item that cannot be opened', (tester) async {
      final driver = (await tester.runAsync(() async {
        final session = SessionDriver(
          item: const EditItem.photo(EditSource.file('/nowhere/at/all.jpg')),
        );
        await session.session.loaded;
        return SurfaceDriver(session);
      }))!;
      await tester.show(driver.surface);
      expect(find.text('This item cannot be opened'), findsOneWidget);
      EditorTextCheck.expectRooted(tester);
      await tester.tap(findPress('Cancel'));
      expect(driver.surface.isOver, isTrue);
    });
  });

  group('a colour from the picture', () {
    Future<(SurfaceDriver, List<EditColor?>)> taking(
      WidgetTester tester,
    ) async {
      final driver = await tester.open();
      driver.surface.enter(EditTool.brush);
      await tester.pumpAndSettle();
      final taken = <EditColor?>[];
      await tester.runAsync(() async {
        unawaited(driver.surface.takeColour().then(taken.add));
        expect(await driver.surface.takeColour(), isNull, reason: 'a burst');
        await pumpEventQueue();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(find.byType(Eyedropper), findsOneWidget);
      return (driver, taken);
    }

    testWidgets('is the one under the finger, and no tool gets the touch', (
      tester,
    ) async {
      final (driver, taken) = await taking(tester);
      expect(driver.surface.accept(), isFalse);
      final area = driver.surface.canvas!.view.value!.result;
      await tester.tapAt(area.topLeft + const Offset(40, 40));
      await tester.pumpAndSettle();
      await tester.runAsync(pumpEventQueue);
      expect(find.byType(Eyedropper), findsNothing);
      expect(taken.single!.argb, 0xFFFF0000);
      expect(driver.session.items, 0);
      expect(driver.surface.accept(), isTrue);
    });

    testWidgets('from the picker goes to the brush and the palette', (
      tester,
    ) async {
      final SurfaceDriver(:surface) = await tester.open();
      surface.enter(EditTool.brush);
      await tester.pumpAndSettle();
      await tester.tap(findPress('Colour'));
      await tester.pumpAndSettle();
      await tester.tap(findPress('All colours'));
      await tester.pumpAndSettle();
      EditorTextCheck.expectRooted(tester);
      await tester.tap(find.bySemanticsLabel(const ColorLabels().eyedropper));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 200));
      }
      final area = surface.canvas!.view.value!.result;
      await tester.tapAt(area.topRight + const Offset(-40, 40));
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();
      const green = EditColor(0xFF00FF00);
      expect(surface.session.paint.value.tool.color, green);
      expect(surface.palette.value.recents.first, green);
    });

    testWidgets('back puts it away and stays in the tool', (tester) async {
      final (driver, taken) = await taking(tester);
      expect(driver.surface.back(), isTrue);
      await tester.pump();
      await tester.runAsync(pumpEventQueue);
      expect(find.byType(Eyedropper), findsNothing);
      expect(taken, [null]);
      expect(driver.surface.value.tool, EditTool.brush);
    });
  });

  testWidgets(
    'Escape goes one level back: the armed shape, the tool, a prompt',
    (tester) async {
      final driver = await tester.open(platform: EditPlatform.desktop);
      final SurfaceDriver(:surface) = driver;
      surface.enter(EditTool.shapes);
      await tester.pumpAndSettle();
      final paint = surface.session.paint
        ..policy = PaintPolicy.$Desktop
        ..chooseShape(PaintShapeKind.star);
      expect(paint.value.armed, PaintShapeKind.star);
      Future<void> escape() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }

      await escape();
      expect(paint.value.armed, isNull);
      expect(surface.value.tool, EditTool.shapes);
      unawaited(surface.popups.askDiscard(EditDiscardReason.tool));
      await tester.pump();
      await escape();
      expect(surface.popups.value, isNull);
      expect(surface.value.tool, EditTool.shapes);
      await escape();
      expect(surface.value.isHome, isTrue);
      expect(surface.isOver, isFalse);
    },
  );

  testWidgets('every tool and its popups are under the text root', (
    tester,
  ) async {
    final driver = await tester.open(
      brief: const EditBrief(
        tools: {...SessionDriver.photoTools, EditTool.blur, EditTool.curves},
      ),
    );
    for (final tool in [
      EditTool.frame,
      EditTool.adjust,
      EditTool.blur,
      EditTool.curves,
      EditTool.brush,
      EditTool.text,
    ]) {
      expect(driver.surface.enter(tool), isTrue);
      await tester.pumpAndSettle();
      EditorTextCheck.expectRooted(tester);
    }
    driver.surface.enter(EditTool.frame);
    await tester.pumpAndSettle();
    await tester.tapWord('Aspect ratio');
    await tester.pumpAndSettle();
    expect(find.text('16:9'), findsOneWidget);
    EditorTextCheck.expectRooted(tester);
  });
}
