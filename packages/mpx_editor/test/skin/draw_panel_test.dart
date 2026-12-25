import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../session/session_driver.dart';
import '../shell/surface_driver.dart';

const _labels = EditorDrawLabels();

extension on WidgetTester {
  /// The drawing over the whole of a phone's screen, [keyboard] of it covered.
  Future<SurfaceDriver> open({
    EditTool tool = EditTool.brush,
    Size size = const Size(390, 844),
    EditPlatform platform = EditPlatform.android,
    EditBrief brief = const EditBrief(tools: SessionDriver.photoTools),
    EditSlots? slots,
    TextDirection direction = TextDirection.ltr,
    double textScale = 1,
  }) async {
    view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(view.reset);
    final driver = (await runAsync(
      () => SurfaceDriver.open(
        platform: platform,
        brief: brief,
        slots: slots ?? EditSlots(pickEntity: (_) async => null),
      ),
    ))!;
    await pumpWidget(
      MaterialApp(
        theme: ThemeData(
          platform: switch (platform) {
            EditPlatform.iOS => TargetPlatform.iOS,
            EditPlatform.macOS => TargetPlatform.macOS,
            EditPlatform.desktop => TargetPlatform.windows,
            _ => TargetPlatform.android,
          },
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: Directionality(textDirection: direction, child: child!),
        ),
        home: EditorTextCheck.unrooted(
          EditSurface(
            controller: driver.surface,
            skin: const EditorSkin(),
            policy: (preset) => preset.copyWith(
              environment: EditEnvironment(
                platform: platform,
                width: EditWidthClass.narrow,
                input: platform == EditPlatform.desktop
                    ? EditInputClass.pointer
                    : EditInputClass.touch,
              ),
            ),
          ),
        ),
      ),
    );
    await pump();
    expect(driver.surface.enter(tool), isTrue);
    await pumpAndSettle();
    return driver;
  }

  Finder named(String label) => find.bySemanticsLabel(label).hitTestable();

  Future<void> tapNamed(String label, {int times = 1}) async {
    for (var i = 0; i < times; i++) {
      await tapAt(getCenter(find.bySemanticsLabel(label).first));
    }
    await pumpAndSettle();
  }
}

EditEntity$Text _text({String says = 'Hi'}) => EditEntity$Text(
  id: const EntityId('text'),
  placement: EntityPlacement(center: SourcePoint(40, 30)),
  text: says,
  style: EntityTextStyle.filled,
  color: const EditColor(0xFFFFFFFF),
  typeface: const TypefaceKey('default'),
  align: EntityTextAlign.center,
  size: 1 / 9,
  maxWidth: 60,
);

EditEntity$Host _sticker() => EditEntity$Host(
  id: const EntityId('sticker'),
  placement: EntityPlacement(center: SourcePoint(40, 30)),
  content: const HostContentKey('a'),
  hint: HostContentHint.sticker,
  baseSize: SourceSize(20, 20),
  animated: false,
);

void main() {
  group('everything fits:', () {
    for (final size in const [Size(320, 568), Size(340, 700), Size(390, 844)]) {
      for (final direction in TextDirection.values) {
        for (final scale in [1.0, 2.0]) {
          for (final tool in [
            EditTool.brush,
            EditTool.text,
            EditTool.stickers,
          ]) {
            final name =
                '${tool.name} at ${size.width.round()}, ${direction.name}, '
                'text $scale';
            testWidgets(name, (tester) async {
              await tester.open(
                tool: tool,
                size: size,
                direction: direction,
                textScale: scale,
              );
              expect(tester.takeException(), isNull);
              EditorTextCheck.expectRooted(tester);
              // Every button is on the screen and can be hit in its middle.
              final screen = Offset.zero & size;
              for (final element in find.byType(EditorPress).evaluate()) {
                final press = element.widget as EditorPress;
                if (press.onPressed == null) continue;
                final button = find.byWidget(press);
                if (button.hitTestable().evaluate().isEmpty) continue;
                final place = tester.getRect(button);
                expect(
                  screen.contains(place.center),
                  isTrue,
                  reason: '${press.label} at $place',
                );
                expect(place.width, greaterThanOrEqualTo(28));
              }
              for (final tab in ['Draw', 'Stickers', 'Text']) {
                expect(tester.named(tab), findsWidgets, reason: tab);
              }
            });
          }
        }
      }
    }
  });

  testWidgets('no word of the engines is on the screen', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.open();
    for (final brush in PaintBrush.values) {
      expect(tester.named(_labels.nameOfBrush(brush)), findsOneWidget);
      expect(find.text(brush.name), findsNothing);
    }
    semantics.dispose();
  });

  group('brushes', () {
    testWidgets('a tap takes one, a burst of taps is one tap', (tester) async {
      final driver = await tester.open();
      final paint = driver.session.session.paint;
      await tester.tapNamed(_labels.marker, times: 5);
      expect(paint.value.brush, PaintBrush.marker);
      expect(driver.surface.value.tool, EditTool.brush);
    });

    testWidgets('a finger that slides over them takes the last', (
      tester,
    ) async {
      final driver = await tester.open();
      final from = tester.getCenter(find.bySemanticsLabel(_labels.pen));
      final to = tester.getCenter(find.bySemanticsLabel(_labels.neon));
      final finger = await tester.startGesture(from);
      for (var i = 1; i <= 10; i++) {
        await finger.moveTo(Offset.lerp(from, to, i / 10)!);
      }
      await finger.up();
      await tester.pumpAndSettle();
      expect(driver.session.session.paint.value.brush, PaintBrush.neon);
    });

    testWidgets('what has no colour offers none', (tester) async {
      final driver = await tester.open();
      await tester.tapNamed(_labels.eraser);
      await tester.tapNamed(_labels.colour);
      expect(driver.surface.popups.value, isNull);
      await tester.tapNamed(_labels.pen);
      await tester.tapNamed(_labels.colour, times: 3);
      expect(driver.surface.popups.value, isNotNull);
    });
  });

  testWidgets('a colour is taken from the palette, which closes', (
    tester,
  ) async {
    final driver = await tester.open();
    await tester.tapNamed(_labels.colour);
    final name = const ColorLabels().nameOf(ColorPalette.standardPresets[3]);
    await tester.tapNamed(name);
    expect(driver.surface.popups.value, isNull);
    expect(
      driver.session.session.paint.value.tool.color,
      ColorPalette.standardPresets[3],
    );
    expect(find.byType(EditorPopover), findsNothing);

    await tester.tapNamed(_labels.colour);
    await tester.tapNamed(const EditorLabels().allColours);
    expect(find.byType(ColorPickerSheet), findsOneWidget);
  });

  testWidgets('a colour tried on a shape stays when the eyedropper is put away '
      'without one: what is seen is what is made', (tester) async {
    final driver = await tester.open();
    await tester.tapNamed(_labels.addShape);
    await tester.tapNamed(_labels.star);
    await tester.tapNamed(_labels.colour);
    await tester.tapNamed(const EditorLabels().allColours);
    final sheet = tester.widget<ColorPickerSheet>(
      find.byType(ColorPickerSheet),
    );
    const red = EditColor(0xFFFF0001);
    sheet.controller.setHex('FF0001');
    await tester.pump();
    sheet.onEyedropper!();
    await tester.pumpAndSettle();
    for (var i = 0; driver.surface.samples.value == null && i < 100; i++) {
      await tester.runAsync(SessionDriver.pump);
      await tester.pump();
    }
    expect(driver.surface.samples.value, isNotNull);
    driver.surface.endTaking(null);
    await tester.pumpAndSettle();

    expect(
      driver.session.recipe.paint!.items.single,
      isA<PaintShape>().having((shape) => shape.color, 'colour', red),
    );
    expect(driver.surface.palette.value.recents.first, red);
  });

  group('shapes', () {
    testWidgets('one is added by its name, and changed for another', (
      tester,
    ) async {
      final driver = await tester.open();
      await tester.tapNamed(_labels.addShape, times: 3);
      await tester.tapNamed(_labels.star, times: 2);
      expect(driver.session.items, 1);
      expect(driver.surface.value.tool, EditTool.shapes);
      expect(find.byType(EditorMenu), findsNothing);
      await tester.tapNamed('${_labels.addShape}, ${_labels.star}');
      await tester.tapNamed(_labels.bubble);
      expect(driver.session.items, 1);
      expect(
        driver.session.recipe.paint!.items.single,
        isA<PaintShape$Bubble>(),
      );
      await tester.tapNamed('${_labels.addShape}, ${_labels.bubble}');
      // Android has no second one of a shape.
      expect(find.text(_labels.duplicate), findsNothing);
      await tester.tapNamed(_labels.delete);
      expect(driver.session.items, 0);
    });

    testWidgets('holding one fills them, and the list stays', (tester) async {
      final driver = await tester.open();
      await tester.tapNamed(_labels.addShape);
      expect(find.text(_labels.filled), findsNothing);
      await tester.longPress(find.text(_labels.star));
      await tester.pumpAndSettle();
      expect(driver.session.session.paint.value.fillsShapes, isTrue);
      expect(find.text(_labels.star), findsOneWidget);
    });

    testWidgets('elsewhere the list has an entry for it', (tester) async {
      final driver = await tester.open(platform: EditPlatform.iOS);
      await tester.tapNamed(_labels.addShape);
      await tester.tapNamed(_labels.filled);
      expect(driver.session.session.paint.value.fillsShapes, isTrue);
      await tester.tapNamed(_labels.ellipse);
      await tester.tapNamed('${_labels.addShape}, ${_labels.ellipse}');
      await tester.tapNamed(_labels.duplicate);
      expect(driver.session.items, 2);
    });
  });

  group('the size', () {
    testWidgets('follows the finger by as much as it moves', (tester) async {
      final driver = await tester.open();
      final paint = driver.session.session.paint;
      final before = paint.value.tool.size;
      final control = tester.getRect(find.bySemanticsLabel(_labels.size));
      expect(control.left, 0);
      // Far from the knob: it does not jump there.
      final finger = await tester.startGesture(Offset(16, control.top + 20));
      await finger.moveBy(const Offset(0, -20));
      await finger.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(milliseconds: 250));
      expect(paint.value.tool.size, greaterThan(before));
      expect(paint.value.tool.size, lessThan(before + 0.3));
      await finger.moveBy(const Offset(0, -1000));
      await finger.up();
      await tester.pumpAndSettle();
      expect(paint.value.tool.size, 1);
      expect(driver.session.items, 0, reason: 'nothing was drawn');
    });

    testWidgets('is on the left from right to left too, and read aloud', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final driver = await tester.open(direction: TextDirection.rtl);
      final size = find.bySemanticsLabel(_labels.size);
      expect(tester.getRect(size).left, 0);
      expect(tester.getSemantics(size).value, '20%');
      tester.semantics.increase(find.semantics.byLabel(_labels.size));
      await tester.pump();
      expect(driver.session.session.paint.value.tool.size, closeTo(0.3, 0.001));
      semantics.dispose();
    });
  });

  group('texts', () {
    testWidgets('the tab adds one to type into, a burst one', (tester) async {
      final driver = await tester.open();
      await tester.tapNamed('Text');
      final entities = driver.session.session.entities;
      expect(entities.value.phase, isA<EntitiesPhase$Editing>());
      await tester.tapNamed(_labels.addText, times: 3);
      tester.testTextInput.enterText('Hello');
      await tester.pump();
      expect((entities.selected! as EditEntity$Text).text, 'Hello');
      expect(driver.surface.value.tool, EditTool.text);
    });

    testWidgets('are typed on after the letters and the colour changed', (
      tester,
    ) async {
      final driver = await tester.open(size: const Size(320, 568));
      await tester.tapNamed('Text');
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.testTextInput.isVisible, isTrue);

      final entities = driver.session.session.entities;
      // Below the pill, which is lower than a finger's reach.
      final typeface = find.bySemanticsLabel('${_labels.typeface}, Default');
      expect(tester.getSize(typeface).height, 44);
      await tester.tapAt(tester.getCenter(typeface) + const Offset(0, 20));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      final menu = tester.getRect(find.byType(SingleChildScrollView).last);
      expect(menu.bottom, lessThan(568 - 260));
      await tester.tapNamed('Serif');
      expect(entities.look.typeface, const TypefaceKey('serif'));

      await tester.tapNamed(_labels.colour);
      await tester.tapNamed(
        const ColorLabels().nameOf(ColorPalette.standardPresets.first),
      );
      expect(entities.look.color, ColorPalette.standardPresets.first);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(entities.value.phase, isA<EntitiesPhase$Editing>());
    });

    testWidgets('line up and change their style with a tap each', (
      tester,
    ) async {
      final driver = await tester.open(tool: EditTool.text);
      final entities = driver.session.session.entities;
      for (final (align, next) in [
        ('Centre', EntityTextAlign.end),
        ('End', EntityTextAlign.start),
        ('Start', EntityTextAlign.center),
      ]) {
        await tester.tapNamed('${_labels.align}, $align');
        expect(entities.look.align, next);
      }
      final before = entities.look.style;
      await tester.tapNamed('${_labels.style}, ${_labels.nameOfStyle(before)}');
      expect(entities.look.style, isNot(before));
    });
  });

  testWidgets('a burst on the stickers asks the host once', (tester) async {
    final asked = <EditContentKind>[];
    await tester.open(
      slots: EditSlots(
        pickEntity: (request) async {
          asked.add(request.kind);
          await Future<void>.delayed(const Duration(milliseconds: 50));
          return null;
        },
      ),
    );
    await tester.tapNamed('Stickers', times: 3);
    expect(asked, [EditContentKind.sticker]);
    await tester.tapNamed(_labels.photo, times: 3);
    expect(asked, [EditContentKind.sticker, EditContentKind.photo]);
  });

  group('undo', () {
    testWidgets('is there where the policy says so, and does one step', (
      tester,
    ) async {
      final driver = await tester.open();
      driver.session
        ..addShape()
        ..addShape();
      await tester.pumpAndSettle();
      await tester.tapNamed(const EditorLabels().undo);
      expect(driver.session.items, 1);
      await tester.tapNamed(const EditorLabels().redo, times: 3);
      expect(driver.session.items, 2);
      await tester.tapNamed(_labels.clear, times: 3);
      expect(driver.session.items, 0);
      await tester.tapNamed(const EditorLabels().undo);
      expect(driver.session.items, 2);
    });
  });

  group('the menu of an entity', () {
    Future<SurfaceDriver> select(
      WidgetTester tester,
      EditPlatform platform,
      EditEntity entity, {
      Offset? at,
    }) async {
      final driver = await tester.open(platform: platform, tool: EditTool.text);
      driver.session.session.entities
        ..restore(EntitiesPart([entity]))
        ..select(entity.id)
        ..openMenu(at: at);
      await tester.pumpAndSettle();
      return driver;
    }

    testWidgets('on Android it is a row over its middle', (tester) async {
      final driver = await select(tester, EditPlatform.android, _sticker());
      final entities = driver.session.session.entities;
      final words = [_labels.delete, _labels.flip, _labels.duplicate];
      for (final word in words) {
        expect(find.text(word).hitTestable(), findsOneWidget);
      }
      final middle = entities.scene.value!.selection!.center;
      final menu = tester.getRect(find.byType(SingleChildScrollView).last);
      expect(menu.bottom, closeTo(middle.dy - 32, 0.01));
      expect(menu.center.dx, closeTo(middle.dx, 0.01));
      expect(menu.height, 48);
      await tester.tapNamed(_labels.duplicate, times: 3);
      expect(entities.value.part!.entities, hasLength(2));
      expect(find.byType(EditorMenu).hitTestable(), findsNothing);
    });

    testWidgets('a touch beside it closes it and does nothing else', (
      tester,
    ) async {
      final driver = await select(tester, EditPlatform.android, _sticker());
      final entities = driver.session.session.entities;
      await tester.tapAt(const Offset(200, 650));
      await tester.pumpAndSettle();
      expect(entities.value.phase, const EntitiesPhase$Idle());
      expect(entities.value.selected, isNotNull);
      expect(find.text(_labels.delete).hitTestable(), findsNothing);
      // And it opens again, with a choice to make.
      entities.openMenu();
      await tester.pumpAndSettle();
      await tester.tapNamed(_labels.delete);
      expect(entities.value.part, isNull);
    });

    testWidgets('on a desktop the look of a text lies open in it', (
      tester,
    ) async {
      const at = Offset(90, 300);
      final driver = await select(
        tester,
        EditPlatform.desktop,
        _text(),
        at: at,
      );
      final entities = driver.session.session.entities;
      EditEntity$Text text() => entities.selected! as EditEntity$Text;
      final menu = find.byType(SingleChildScrollView).last;
      expect(tester.getRect(menu).topLeft, at);
      double top(String word) => tester.getTopLeft(find.text(word).last).dy;
      final words = [
        for (final style in EntityTextStyle.values) _labels.nameOfStyle(style),
        _labels.typeface,
        _labels.align,
        _labels.edit,
        _labels.duplicate,
        _labels.delete,
      ];
      expect(words.map(top), orderedEquals([...words.map(top)]..sort()));
      // The line lies between the look and the rest.
      expect(
        top(_labels.edit) - top(_labels.align),
        greaterThan(top(_labels.align) - top(_labels.typeface)),
      );
      await tester.tapNamed(_labels.styleFramed);
      expect(text().style, EntityTextStyle.framed);
      expect(entities.value.phase, const EntitiesPhase$Idle());

      entities.openMenu(at: at);
      await tester.pumpAndSettle();
      await tester.tap(find.text(_labels.typeface).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Monospace'));
      await tester.pumpAndSettle();
      expect(text().typeface, const TypefaceKey('mono'));
    });

    testWidgets('the alignment goes to the next while the menu stays, and '
        'each is a step', (tester) async {
      final driver = await select(
        tester,
        EditPlatform.desktop,
        _text(),
        at: const Offset(90, 300),
      );
      final entities = driver.session.session.entities;
      final before = (entities.selected! as EditEntity$Text).align;
      final seen = <EntityTextAlign>{before};
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text(_labels.align).last);
        await tester.pump(const Duration(milliseconds: 40));
        expect(entities.value.phase, isA<EntitiesPhase$Menu>());
        seen.add((entities.selected! as EditEntity$Text).align);
      }
      expect(seen, EntityTextAlign.values.toSet());
      expect((entities.selected! as EditEntity$Text).align, before);
      await tester.pumpAndSettle();
      expect(find.text(_labels.align).hitTestable(), findsWidgets);
      driver.surface.undo();
      expect((entities.selected! as EditEntity$Text).align, isNot(before));
    });

    testWidgets('in the browser the look of a text is in groups', (
      tester,
    ) async {
      const at = Offset(90, 400);
      final driver = await select(tester, EditPlatform.web, _text(), at: at);
      final entities = driver.session.session.entities;
      EditEntity$Text text() => entities.selected! as EditEntity$Text;
      await tester.tapNamed(_labels.style);
      await tester.tapNamed(_labels.styleFramed);
      expect(text().style, EntityTextStyle.framed);
      expect(entities.value.phase, const EntitiesPhase$Idle());
    });

    testWidgets('back closes it, then the selection, then the tool', (
      tester,
    ) async {
      final driver = await select(tester, EditPlatform.iOS, _sticker());
      final entities = driver.session.session.entities
        ..restore(EntitiesPart([_sticker(), _text()]))
        ..select(const EntityId('sticker'))
        ..openMenu();
      await tester.pumpAndSettle();
      // Above the frame, which it leaves in sight.
      expect(
        tester.getRect(find.byType(SingleChildScrollView).last).bottom,
        lessThan(entities.scene.value!.selection!.bounds.top - 12),
      );
      expect(find.text(_labels.bringForward), findsOneWidget);
      expect(driver.surface.back(), isTrue);
      await tester.pumpAndSettle();
      expect(entities.value.selected, isNotNull);
      expect(find.text(_labels.delete).hitTestable(), findsNothing);
      driver.surface.back();
      expect(entities.value.selected, isNull);
      expect(driver.surface.value.tool, EditTool.text);
    });
  });
}
