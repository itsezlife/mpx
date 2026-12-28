import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../shell/surface_driver.dart';
import 'skin_driver.dart';
import 'skin_finders.dart';

/// A page under the editor, in a skin that lets it through.
class _GlassSkin extends EditorSkin {
  const _GlassSkin()
    : super(
        const EditorLook(tokens: EditorTokens(background: Color(0x80101010))),
      );

  @override
  Widget buildBackdrop(BuildContext context) =>
      const ColoredBox(key: Key('backdrop'), color: Color(0x80101010));
}

void main() {
  group('the form', () {
    // By the width alone, on every platform.
    for (final platform in EditPlatform.values) {
      for (final (width, form) in [
        (390.0, EditorForm.phone),
        (1200.0, EditorForm.column),
      ]) {
        testWidgets('of ${platform.name} at $width is ${form.name}', (
          tester,
        ) async {
          final driver = await tester.openSkin(
            platform: platform,
            width: width,
            policy: (_) => EditPolicy.forEnvironment(
              EditEnvironment(
                platform: platform,
                width: width < 600
                    ? EditWidthClass.narrow
                    : EditWidthClass.wide,
                input: EditInputClass.pointer,
              ),
            ),
          );
          expect(const EditorLook().formOf(driver.surface), form);
          expect(
            find.byType(EditorColumnTools),
            form == EditorForm.column ? findsOneWidget : findsNothing,
          );
        });
      }
    }

    testWidgets('of a look that has one is that at every width', (
      tester,
    ) async {
      for (final width in [390.0, 1200.0]) {
        final driver = await tester.openSkin(
          width: width,
          platform: EditPlatform.desktop,
          skin: const EditorSkin(EditorLook.$Desktop),
        );
        expect(EditorLook.$Desktop.formOf(driver.surface), EditorForm.window);
        for (final tool in [EditTool.frame, EditTool.adjust, EditTool.brush]) {
          await tester.goInto(driver, tool);
          expect(tester.takeException(), isNull);
          expect(find.byType(EditorColumn), findsNothing);
          driver.surface.accept();
          await tester.pumpAndSettle();
        }
      }
    });
  });

  group('no field is lost when one is changed:', () {
    // Of each class: every field is a parameter of its `copyWith`, and goes
    // from there into the field of that name.
    for (final (file, names) in [
      ('skin/editor_look.dart', ['EditorLook']),
      (
        'skin/editor_tokens.dart',
        [
          'EditorTokens',
          'EditorColumnTokens',
          'EditorSliderTokens',
          'EditorWheelTokens',
          'EditorVideoTokens',
        ],
      ),
      (
        'skin/window/window_tokens.dart',
        ['EditorWindowTokens', 'EditorBackdropTokens'],
      ),
      ('skin/window/window_video_tokens.dart', ['EditorWindowVideoTokens']),
      ('video/video_cover_motion.dart', ['VideoCoverTiming']),
      ('skin/window/window_size_tokens.dart', ['EditorWindowSizeTokens']),
      ('skin/editor_motion.dart', ['EditorMotion']),
      ('skin/editor_switch.dart', ['EditorSwitchMotion', 'EditorSwitchLeg']),
      ('crop/crop_motion.dart', ['CropMotion']),
      ('skin/editor_labels.dart', ['EditorLabels']),
      ('skin/editor_glyphs.dart', ['EditorGlyphs']),
      (
        'skin/draw/draw_look.dart',
        [
          'EditorDrawLook',
          'EditorDrawTokens',
          'EditorDrawLabels',
          'EditorDrawGlyphs',
        ],
      ),
      ('skin/menu/editor_menu_policy.dart', ['EditorMenuPolicy']),
      ('skin/menu/editor_popover.dart', ['EditorPopoverTokens']),
      ('color/color_labels.dart', ['ColorLabels']),
      ('color/color_tokens.dart', ['ColorTokens']),
      ('surface/editor_sheet.dart', ['EditorSheetTokens']),
      ('surface/editor_press_tokens.dart', ['EditorPressTokens']),
      ('surface/editor_ripple.dart', ['EditorRipple']),
      ('render/canvas/crop_frame_painter.dart', ['CropFrameTokens']),
      ('render/canvas/canvas_marks.dart', ['CanvasMarkTokens']),
      ('render/canvas/adjust_scene_painter.dart', ['AdjustSceneTokens']),
      ('render/canvas/cutout_scene_painter.dart', ['CutoutSceneTokens']),
      ('shell/edit_policy.dart', ['EditPolicy']),
      ('shell/edit_switch_timing.dart', ['EditSwitchTiming', 'EditSwitchLeg']),
    ]) {
      final source = File('lib/src/$file').readAsStringSync();
      for (final name in names) {
        test(name, () {
          final from = source.indexOf('final class $name ');
          final whole = source.substring(from, source.indexOf('\n}\n', from));
          final fields = {
            for (final match in RegExp(
              r'^  final [^;=]*?(\w+);$',
              multiLine: true,
            ).allMatches(whole))
              match[1]!,
          };
          expect(fields, isNotEmpty);
          final copy = whole
              .substring(whole.indexOf('$name copyWith({'))
              .replaceAll(RegExp(r'\s+'), ' ');
          final given = {
            for (final match in RegExp(
              r'(\w+): (?:\1 \?\? this\.\1|'
              r'\1 == null \? this\.\1 : \1\(\))[,)]',
            ).allMatches(copy))
              match[1]!,
          };
          expect(given, fields);
        });
      }
    }

    test('and a field that may be nothing can be made nothing', () {
      const look = EditorLook.$Desktop;
      expect(look.copyWith().form, EditorForm.window);
      expect(look.copyWith(form: () => null).form, isNull);
      expect(
        look.copyWith(motion: const EditorMotion()).press,
        EditorPressTokens.$Desktop,
      );
    });
  });

  testWidgets('the look reaches what is tapped, the bars and the notice', (
    tester,
  ) async {
    const press = EditorPressTokens(hoverFill: Color(0xFF00FF00));
    const skin = EditorSkin(
      EditorLook(
        press: press,
        tokens: EditorTokens(noticeMargin: 30),
        motion: EditorMotion(notice: Duration(milliseconds: 40)),
      ),
    );
    await tester.openSkin(skin: skin);
    expect(EditorPressScope.of(tester.element(findPress('Draw'))), press);
    expect(skin.noticeMargin, 30);
    expect(skin.noticeFade, const Duration(milliseconds: 40));
    expect(skin.timing, const EditSwitchTiming());
  });

  testWidgets('the colours have the tokens of the look, the picker too', (
    tester,
  ) async {
    const tokens = ColorTokens(
      swatch: 30,
      sheet: EditorSheetTokens(form: EditorSheetForm.box),
    );
    final driver = await tester.openSkin(
      skin: const EditorSkin(EditorLook(colourTokens: tokens)),
    );
    await tester.goInto(driver, EditTool.brush);
    await tester.tap(find.byType(EditorColourButton));
    await tester.pumpAndSettle();
    expect(tester.widget<ColorLine>(find.byType(ColorLine)).tokens, tokens);
    await tester.tap(findPress('All colours').last);
    await tester.pumpAndSettle();
    final picker = find.byType(ColorPickerSheet);
    expect(tester.widget<ColorPickerSheet>(picker).tokens, tokens);
    expect(tester.getRect(picker).bottom, lessThan(780));
  });

  group('what is behind the picture', () {
    test('is opaque as its colour is', () {
      expect(const EditorSkin().isOpaque, isTrue);
      expect(const _GlassSkin().isOpaque, isFalse);
    });

    testWidgets("is the skin's, and a page's colour in its place", (
      tester,
    ) async {
      final driver = await tester.openSkin(skin: const _GlassSkin());
      expect(find.byKey(const Key('backdrop')), findsOneWidget);
      await tester.pumpWidget(
        MaterialApp(
          home: EditSurface(
            controller: driver.surface,
            skin: const _GlassSkin(),
            background: const Color(0xFF000000),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('backdrop')), findsNothing);
    });
  });

  group('the keys of a desktop', () {
    Future<SurfaceDriver> open(WidgetTester tester) async {
      final driver = await tester.openSkin(
        platform: EditPlatform.desktop,
        policy: (_) => EditPolicy.$Desktop,
      );
      await tester.goInto(driver, EditTool.stickers);
      driver.session.addSticker();
      await tester.pumpAndSettle();
      return driver;
    }

    Future<void> control(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    testWidgets('work on what is selected, and Enter keeps it', (tester) async {
      final driver = await open(tester);
      final entities = driver.surface.session.entities;
      await control(tester, LogicalKeyboardKey.keyD);
      expect(entities.value.part!.entities, hasLength(2));
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expect(entities.value.part!.entities, hasLength(1));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(driver.surface.value.isHome, isTrue);
      expect(entities.value.part!.entities, hasLength(1));
    });

    testWidgets('stand in the menu', (tester) async {
      final driver = await open(tester);
      driver.surface.session.entities.openMenu();
      await tester.pumpAndSettle();
      expect(find.text('Ctrl+D'), findsOneWidget);
      expect(find.text('Delete'), findsNWidgets(2));
    });

    testWidgets('are not heard on a phone', (tester) async {
      final driver = await tester.openSkin();
      await tester.goInto(driver, EditTool.brush);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(driver.surface.value.tool, EditTool.brush);
    });
  });
}
