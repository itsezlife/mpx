import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../session/session_driver.dart';
import '../shell/surface_driver.dart';
import 'skin_driver.dart';
import 'skin_finders.dart';
import 'window_driver.dart';

const _labels = EditorLabels();
const _draw = EditorDrawLabels();
const _colours = ColorLabels();

void main() {
  PaintController paintOf(SurfaceDriver driver) => driver.session.session.paint;
  EditColor colourOf(SurfaceDriver driver) => paintOf(driver).value.tool.color;

  Finder inBox(String word) => find.descendant(
    of: find.byType(ColorPickerSheet),
    matching: find.text(word),
  );

  group('the brushes', () {
    testWidgets('are close together in the middle of the bar', (tester) async {
      await tester.openPaint();
      final places = [
        tester.getRect(findPress(_draw.colour)),
        for (final brush in PaintController.brushesFor(EditSourceKind.photo))
          tester.getRect(findPress(_draw.nameOfBrush(brush))),
      ];
      for (final (index, place) in places.indexed) {
        expect(place.width, closeTo(38, 0.01));
        if (index > 0)
          expect(place.left, closeTo(places[index - 1].right, .01));
      }
      expect((places.first.left + places.last.right) / 2, closeTo(600, 0.01));
    });

    testWidgets('the mark slides to the next one as large as it is, and '
        'turns back from where it is', (tester) async {
      await tester.openPaint();
      final row = find.ancestor(
        of: findPress(_draw.pen),
        matching: find.byWidgetPredicate(
          (it) => it is CustomPaint && it.painter != null,
        ),
      );
      (double, double) mark() {
        late (double, double) found;
        expect(
          tester.renderObject(row.first),
          paints..something((method, arguments) {
            if (method != #drawCircle) return false;
            found = ((arguments[0] as Offset).dx, arguments[1] as double);
            return true;
          }),
        );
        return found;
      }

      expect(mark(), (19, 15));
      await tester.tap(findPress(_draw.marker));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final half = 19 + 76 * Curves.easeOutCirc.transform(0.5);
      expect(mark().$1, closeTo(half, 0.01));
      expect(mark().$2, 15);
      await tester.tap(findPress(_draw.pen));
      await tester.pump();
      expect(mark().$1, closeTo(half, 0.01));
      await tester.pumpAndSettle();
      expect(mark(), (19, 15));
    });

    testWidgets('none is marked while a shape is worked with, and a press on '
        'the shapes puts away the one to draw', (tester) async {
      final driver = await tester.openPaint();
      final paint = paintOf(driver)..chooseShape(PaintShapeKind.star);
      await tester.pumpAndSettle();
      expect(paint.value.armed, PaintShapeKind.star);
      await tester.tap(findPress(_labels.shapes));
      await tester.pumpAndSettle();
      expect(paint.value.armed, isNull);
      expect(driver.surface.popups.value, isNull);
      await tester.tap(findPress(_labels.shapes));
      await tester.pumpAndSettle();
      expect(driver.surface.popups.value, isNotNull);
      expect(tester.takeException(), isNull);
    });
  });

  group('the colours', () {
    List<EditColor> shown(WidgetTester tester) => [
      for (final press in tester.widgetList<EditorPress>(
        find.descendant(
          of: find.byType(ColorLine),
          matching: find.byType(EditorPress),
        ),
      ))
        EditColor(
          0xFF000000 | int.parse(press.label.split('#').last, radix: 16),
        ),
    ];

    testWidgets('take the place of the brushes at once, the ten and the one '
        'in use, and undo stays', (tester) async {
      final driver = await tester.openPaint();
      await tester.tap(findPress(_draw.colour));
      await tester.pump();
      expect(findPress(_draw.pen), findsNothing);
      expect(findPress(_labels.undo), findsOneWidget);
      expect(shown(tester), [...ColorPalette.desktopPresets, colourOf(driver)]);
      expect(findPress(_labels.allColours).hitTestable(), findsOneWidget);
      EditorTextCheck.expectRooted(tester);
    });

    testWidgets('one is taken, and the brushes are back', (tester) async {
      final driver = await tester.openPaint();
      await tester.tap(findPress(_draw.colour));
      await tester.pump();
      const blue = EditColor(0xFF3051E3);
      final button = tester.getCenter(findPress(_colours.nameOf(blue)));
      for (var i = 0; i < 3; i++) {
        await tester.tapAt(button);
      }
      await tester.pumpAndSettle();
      expect(colourOf(driver), blue);
      expect(findPress(_draw.pen), findsOneWidget);
      // One of the ten is not there twice.
      await tester.tap(findPress(_draw.colour));
      await tester.pump();
      expect(shown(tester), ColorPalette.desktopPresets);
    });

    testWidgets('stay while the user draws; Escape, the brush and the way '
        'out put them away', (tester) async {
      final driver = await tester.openPaint();
      Future<void> open() async {
        await tester.tap(findPress(_draw.colour));
        await tester.pump();
        expect(find.byType(ColorLine), findsOneWidget);
      }

      await open();
      final center = driver.surface.canvas!.view.value!.result.center;
      await tester.dragFrom(center, const Offset(60, 20));
      await tester.pumpAndSettle();
      expect(paintOf(driver).value.paint, isNotNull);
      expect(find.byType(ColorLine), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byType(ColorLine), findsNothing);
      expect(driver.surface.value.mode, EditMode.draw);

      await open();
      await tester.tap(findPress(_labels.brush));
      await tester.pump();
      expect(find.byType(ColorLine), findsNothing);

      await open();
      driver.surface.accept();
      await tester.pumpAndSettle();
      await tester.goInto(driver, EditTool.brush);
      expect(find.byType(ColorLine), findsNothing);
    });

    testWidgets('go while there is nothing they are for', (tester) async {
      final driver = await tester.openPaint();
      await tester.tap(findPress(_draw.colour));
      await tester.pump();
      paintOf(driver).setBrush(PaintBrush.eraser);
      await tester.pumpAndSettle();
      expect(find.byType(ColorLine), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a narrow window drops the last ones, not the one in use', (
      tester,
    ) async {
      final driver = await tester.openPaint(width: 340);
      await tester.tap(findPress(_draw.colour));
      await tester.pump();
      final colours = shown(tester);
      expect(colours.length, lessThan(11));
      expect(colours.last, colourOf(driver));
      expect(colours.first, ColorPalette.desktopPresets.first);
      expect(tester.takeException(), isNull);
    });
  });

  group('all colours', () {
    Future<(SurfaceDriver, EditColor)> open(WidgetTester tester) async {
      final driver = await tester.openPaint();
      final before = colourOf(driver);
      await tester.tap(findPress(_draw.colour));
      await tester.pump();
      await tester.tap(findPress(_labels.allColours));
      await tester.pumpAndSettle();
      expect(find.byType(ColorPickerSheet), findsOneWidget);
      EditorTextCheck.expectRooted(tester);
      return (driver, before);
    }

    Future<void> tryOne(WidgetTester tester, SurfaceDriver driver) async {
      final before = colourOf(driver);
      await tester.tapAt(
        tester.getRect(find.byType(ColorPickerSheet)).topLeft +
            const Offset(200, 100),
      );
      await tester.pump();
      expect(colourOf(driver), isNot(before));
    }

    testWidgets('done keeps the one that was tried', (tester) async {
      final (driver, before) = await open(tester);
      await tryOne(tester, driver);
      final tried = colourOf(driver);
      await tester.tap(inBox(_colours.done));
      await tester.pumpAndSettle();
      expect(colourOf(driver), tried);
      expect(tried, isNot(before));
      // It is the eleventh, for as long as it is in use, and no preset.
      expect(driver.surface.palette.value.colors, ColorPalette.desktopPresets);
    });

    for (final (name, leave) in <(String, Future<void> Function(WidgetTester))>[
      ('cancel', (tester) => tester.tap(inBox(_colours.cancel))),
      ('beside it', (tester) => tester.tapAt(const Offset(10, 10))),
      ('Escape', (tester) => tester.sendKeyEvent(LogicalKeyboardKey.escape)),
    ]) {
      testWidgets('$name gives back the one there was', (tester) async {
        final (driver, before) = await open(tester);
        await tryOne(tester, driver);
        await leave(tester);
        await tester.pumpAndSettle();
        expect(find.byType(ColorPickerSheet), findsNothing);
        expect(colourOf(driver), before);
        expect(driver.surface.value.mode, EditMode.draw);
        // The keys are the editor's again.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(driver.surface.value.isHome, isTrue);
      });
    }

    Future<void> takeFromPicture(
      WidgetTester tester,
      SurfaceDriver driver,
    ) async {
      tester
          .widget<ColorPickerSheet>(find.byType(ColorPickerSheet))
          .onEyedropper!();
      await tester.pumpAndSettle();
      for (var i = 0; driver.surface.samples.value == null && i < 100; i++) {
        await tester.runAsync(SessionDriver.pump);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.byType(Eyedropper), findsOneWidget);
    }

    testWidgets('a colour of the picture is the eleventh in the line', (
      tester,
    ) async {
      final (driver, before) = await open(tester);
      await takeFromPicture(tester, driver);
      await tester.tapAt(driver.surface.canvas!.view.value!.result.center);
      await tester.pumpAndSettle();
      expect(find.byType(Eyedropper), findsNothing);
      final taken = colourOf(driver);
      expect(taken, isNot(before));
      await tester.tap(findPress(_draw.colour));
      await tester.pump();
      expect(find.byType(ColorLine), findsOneWidget);
      expect(findPress(_colours.nameOf(taken)), findsOneWidget);
      expect(driver.surface.palette.value.colors, ColorPalette.desktopPresets);
    });

    testWidgets('Escape over the picture gives back the one there was, not the '
        'one tried in the box', (tester) async {
      final (driver, before) = await open(tester);
      await tryOne(tester, driver);
      await takeFromPicture(tester, driver);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(Eyedropper), findsNothing);
      expect(colourOf(driver), before);
      expect(driver.surface.value.mode, EditMode.draw);
    });

    testWidgets('cancelled over a shape it is as it was, and no step', (
      tester,
    ) async {
      final driver = await tester.openPaint();
      final paint = paintOf(driver)..addShape(PaintShapeKind.rectangle);
      await tester.pumpAndSettle();
      final before = paint.value.shape;
      await tester.tap(findPress(_draw.colour));
      await tester.pump();
      await tester.tap(findPress(_labels.allColours));
      await tester.pumpAndSettle();
      await tester.tapAt(
        tester.getRect(find.byType(ColorPickerSheet)).topLeft +
            const Offset(200, 100),
      );
      await tester.pump();
      expect(paint.value.shape, isNot(before));
      await tester.tap(inBox(_colours.cancel));
      await tester.pumpAndSettle();
      expect(paint.value.shape, before);
      // One step back is the shape itself.
      driver.surface.undo();
      expect(paint.value.paint, isNull);
    });
  });

  group('the host', () {
    final sticker = EntityPick.host(
      content: const HostContentKey('sticker'),
      size: SourceSize(40, 40),
    );

    testWidgets('is told where the button of the stickers is, and the keys '
        'are the editor\'s once it has answered', (tester) async {
      final asked = <EditContentRequest>[];
      final driver = await tester.openPaint(
        slots: EditSlots(
          pickEntity: (request) async {
            asked.add(request);
            return sticker;
          },
        ),
      );
      final button = tester.getRect(findPress(_labels.stickers));
      await tester.tap(findPress(_labels.stickers));
      await tester.pumpAndSettle();
      expect(asked.single.kind, EditContentKind.sticker);
      expect(asked.single.anchor, button);
      final entities = driver.session.session.entities;
      expect(entities.value.part!.entities, hasLength(1));
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(entities.value.part, isNull);
    });

    testWidgets(
      'gives what the keys paste',
      (tester) async {
        final driver = await tester.openPaint(
          tool: null,
          slots: EditSlots(paste: (_) async => sticker),
        );
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pumpAndSettle();
        expect(
          driver.session.session.entities.value.part!.entities,
          hasLength(1),
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  });
}
