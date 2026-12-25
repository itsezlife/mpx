import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../render/render_fixtures.dart';
import '../shell/surface_driver.dart';
import 'skin_driver.dart';
import 'skin_finders.dart';

const EditorSkin _window = EditorSkin(EditorLook.$Desktop);

// What a desktop's chat asks of a photo: no colours, no cutout.
const EditBrief _photo = EditBrief(
  tools: {
    EditTool.frame,
    EditTool.mirror,
    EditTool.turn,
    EditTool.ratios,
    EditTool.brush,
    EditTool.shapes,
    EditTool.text,
    EditTool.stickers,
  },
);

/// A backdrop of a host's own.
class _PlainSkin extends EditorSkin {
  const _PlainSkin() : super(EditorLook.$Desktop);

  @override
  Widget buildBackdrop(BuildContext context) =>
      const ColoredBox(key: Key('own'), color: Color(0xE6101010));
}

extension on WidgetTester {
  Future<SurfaceDriver> openWindow({
    double width = 1200,
    double height = 780,
    EditBrief brief = _photo,
    EditPlatform platform = EditPlatform.macOS,
    EditorSkin skin = _window,
    TextDirection direction = TextDirection.ltr,
    EditSlots slots = const EditSlots(),
    double text = 1,
  }) => openSkin(
    width: width,
    height: height,
    brief: brief,
    platform: platform,
    skin: skin,
    direction: direction,
    slots: slots,
    text: text,
    policy: (_) => EditPolicy.$Desktop,
  );

  Rect pressOf(String label) => getRect(findPress(label).hitTestable());

  /// Where the bars that are in sight lie, from the top.
  List<Rect> get bars => [
    for (final plate in find.byType(EditorWindowPlate).evaluate())
      if (getRect(find.byWidget(plate.widget)) case final rect
          when rect.top < view.physicalSize.height)
        rect,
  ]..sort((a, b) => a.top.compareTo(b.top));

  List<String> get buttons => [
    for (final press in widgetList<EditorPress>(
      find.byType(EditorPress).hitTestable(),
    ))
      press.label,
  ];
}

void main() {
  const labels = EditorLabels();

  test('the look of an environment: the form of each platform and width', () {
    const rows = {
      EditPlatform.android: null,
      EditPlatform.iOS: null,
      EditPlatform.macOS: EditorForm.window,
      EditPlatform.desktop: EditorForm.window,
      EditPlatform.web: null,
    };
    expect(rows.keys, EditPlatform.values);
    for (final MapEntry(key: platform, value: form) in rows.entries) {
      for (final width in EditWidthClass.values) {
        for (final input in EditInputClass.values) {
          final look = EditorLook.forEnvironment(
            EditEnvironment(platform: platform, width: width, input: input),
          );
          // Null follows the width: the phone's form and the column.
          expect(look.form, form, reason: '$platform $width $input');
          expect(look, switch (platform) {
            EditPlatform.iOS => const EditorLook(press: EditorPressTokens.$IOS),
            _ when form == null => const EditorLook(),
            _ => EditorLook.$Desktop,
          });
        }
      }
    }
  });

  group('the bars', () {
    for (final width in [420.0, 700.0, 1200.0]) {
      testWidgets('lie at $width as at every width, one at rest and two in '
          'the drawing, and the picture stands', (tester) async {
        final driver = await tester.openWindow(width: width);
        final wide = width - 4 < 418 ? width - 4 : 418.0;
        final low = Rect.fromLTWH((width - wide) / 2, 712, wide, 48);
        expect(tester.bars, [low]);
        expect(tester.buttons, [
          labels.cancel,
          labels.mirror,
          labels.turn,
          labels.brush,
          labels.ratios,
          labels.done,
        ]);
        Rect picture() => driver.surface.canvas!.view.value!.result;
        final resting = picture();
        expect(resting.left, greaterThanOrEqualTo(25));
        expect(resting.bottom, lessThanOrEqualTo(780 - 146));

        await tester.goInto(driver, EditTool.brush);
        expect(tester.bars, [low.shift(const Offset(0, -54)), low]);
        expect(picture(), resting);
        driver.surface.cancel();
        await tester.pumpAndSettle();
        expect(tester.bars, [low]);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('leave with their own curve and arrive with theirs, whole, '
        'from under the window', (tester) async {
      final driver = await tester.openWindow();
      expect(driver.surface.enter(EditTool.brush), isTrue);
      await tester.pump();
      double top() => tester
          .getRect(find.byType(EditorWindowCropBar, skipOffstage: false).first)
          .top;
      // From 712 to twice the window's height.
      const way = 2 * 780 - 712.0;
      for (final at in [50, 80]) {
        await tester.pump(Duration(milliseconds: at == 50 ? 50 : 30));
        expect(
          top(),
          closeTo(712 + way * Curves.easeInCirc.transform(at / 100), 0.5),
        );
      }
      expect(find.byType(Opacity).hitTestable(), findsNothing);
      await tester.pump(const Duration(milliseconds: 20));
      expect(driver.surface.value.mode, EditMode.draw);
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        tester.getRect(find.byType(EditorWindowDrawBar)).top,
        closeTo(712 + way * (1 - Curves.easeOutCirc.transform(0.5)), 0.5),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      expect(driver.surface.value.isResting, isTrue);
    });

    testWidgets('with less motion are there at once', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final driver = await tester.openWindow();
      expect(driver.surface.enter(EditTool.brush), isTrue);
      await tester.pump();
      expect(driver.surface.value.isResting, isTrue);
      expect(tester.bars, hasLength(2));
    });

    testWidgets('a burst enters one tool, and leaves it once', (tester) async {
      final driver = await tester.openWindow();
      await tester.burst(labels.brush);
      expect(driver.surface.value.mode, EditMode.draw);
      await tester.burst(labels.cancel);
      expect(driver.surface.value.isHome, isTrue);
      expect(driver.surface.isOver, isFalse);
    });

    testWidgets('fit a large text and the other direction', (tester) async {
      for (final direction in TextDirection.values) {
        final driver = await tester.openWindow(
          width: 420,
          text: 2,
          direction: direction,
        );
        expect(tester.takeException(), isNull);
        final cancel = tester.pressOf(labels.cancel);
        final done = tester.pressOf(labels.done);
        expect(cancel.left < done.left, direction == TextDirection.ltr);
        await tester.goInto(driver, EditTool.brush);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('in every tool are under the text root', (tester) async {
      final driver = await tester.openWindow();
      EditorTextCheck.expectRooted(tester);
      for (final tool in [EditTool.brush, EditTool.text]) {
        await tester.goInto(driver, tool);
        EditorTextCheck.expectRooted(tester);
      }
    });

    testWidgets('a host whose own bars finish the edit has no words at rest', (
      tester,
    ) async {
      final driver = await tester.openWindow(
        slots: const EditSlots(hasOwnEnd: true),
      );
      expect(tester.buttons, isNot(contains(labels.done)));
      await tester.goInto(driver, EditTool.brush);
      expect(tester.buttons, contains(labels.done));
    });
  });

  group('the crop', () {
    testWidgets('mirrors and turns from its bar; what is on is lit', (
      tester,
    ) async {
      final driver = await tester.openWindow();
      bool? isOn(String label) =>
          tester.widget<EditorPress>(findPress(label)).isSelected;
      expect((isOn(labels.mirror), isOn(labels.turn)), (false, null));
      await tester.tap(findPress(labels.mirror));
      await tester.tap(findPress(labels.turn));
      await tester.pumpAndSettle();
      expect((isOn(labels.mirror), isOn(labels.turn)), (true, null));
      expect(driver.surface.session.crop.value.geometry?.mirrored, true);
    });

    testWidgets('has its ratios in a menu at the button', (tester) async {
      final driver = await tester.openWindow();
      final crop = driver.surface.session.crop;
      await tester.burst(labels.ratios);
      final menu = tester.getRect(find.byType(EditorMenu));
      expect(menu.size, isNot(Size.zero));
      expect(
        find.text(labels.nameOfRatio(const CropRatio.of(1, 1))),
        findsOneWidget,
      );
      EditorTextCheck.expectRooted(tester);
      await tester.tap(find.text(labels.nameOfRatio(const CropRatio.of(1, 1))));
      await tester.pumpAndSettle();
      expect(crop.isLockedTo(const CropRatio.of(1, 1)), isTrue);
      expect(find.byType(EditorMenu), findsNothing);
    });

    testWidgets('has the corners of a sticker in a menu, under what they are '
        'for', (tester) async {
      final driver = await tester.openWindow(
        brief: EditPolicy.$Desktop.briefFor(
          EditScenario.sticker,
          EditSourceKind.photo,
        ),
      );
      expect(findPress(labels.corners).hitTestable(), findsOneWidget);
      await tester.tap(findPress(labels.corners).hitTestable());
      await tester.pumpAndSettle();
      expect(find.text(labels.cornersHint), findsOneWidget);
      final radii = driver.surface.session.crop.cornerRadii;
      await tester.tap(find.text(labels.nameOfCorners(radii.last)));
      await tester.pumpAndSettle();
      expect(driver.session.session.settings.value.cornerRadius, radii.last);
    });

    testWidgets('does nothing while its bar leaves', (tester) async {
      final driver = await tester.openWindow();
      driver.surface.enter(EditTool.brush);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.tap(findPress(labels.turn), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(driver.surface.session.crop.value.geometry, isNull);
    });
  });

  testWidgets('the colours a host turns on are an icon in the bar of the '
      'crop, and their controls a second bar', (tester) async {
    for (final width in [420.0, 1200.0]) {
      final driver = await tester.openWindow(
        width: width,
        brief: SkinTester.photo,
      );
      expect(tester.takeException(), isNull);
      expect(findPress(labels.adjust).hitTestable(), findsOneWidget);
      await tester.tap(findPress(labels.adjust).hitTestable());
      await tester.pumpAndSettle();
      expect(driver.surface.value.mode, EditMode.colour);
      expect(tester.takeException(), isNull);
      final [upper, lower] = tester.bars;
      expect((upper.left, upper.right), (lower.left, lower.right));
      expect(upper.bottom, lower.top - 6);
      EditorTextCheck.expectRooted(tester);
    }
  });

  testWidgets('undo and redo are at the ends of the upper bar', (tester) async {
    final driver = await tester.openWindow();
    await tester.goInto(driver, EditTool.brush);
    final [upper, _] = tester.bars;
    expect(tester.getRect(findPress(labels.undo)).left, upper.left);
    expect(tester.getRect(findPress(labels.redo)).right, upper.right);
  });

  testWidgets('Escape closes over an edit without a question; a host turns '
      'it on', (tester) async {
    for (final asks in [false, true]) {
      final driver = await tester.openSkin(
        width: 1200,
        brief: _photo,
        platform: EditPlatform.macOS,
        skin: _window,
        policy: (_) =>
            EditPolicy.$Desktop.copyWith(asksOnClose: asks ? true : null),
      );
      driver.surface.session.crop.mirror();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(driver.surface.popups.value != null, asks);
      expect(driver.surface.isOver, !asks);
    }
  });

  testWidgets('a host changes one value and one part', (tester) async {
    const preset = EditorLook.$Desktop;
    await tester.openWindow(
      skin: EditorSkin(
        preset.copyWith(
          tokens: preset.tokens.copyWith(
            window: preset.tokens.window.copyWith(barWidth: 300),
          ),
        ),
      ),
    );
    expect(tester.bars.single.width, 300);

    await tester.openWindow(skin: const _PlainSkin());
    expect(find.byKey(const Key('own')), findsOneWidget);
    expect(find.byType(EditorBackdrop), findsNothing);
    expect(tester.bars.single.width, 418);
  });

  testWidgets('opened on a desktop without a look it is the window, over the '
      'page', (tester) async {
    for (final (platform, isWindow) in [
      (TargetPlatform.macOS, true),
      (TargetPlatform.windows, true),
      (TargetPlatform.linux, true),
      (TargetPlatform.android, false),
    ]) {
      final image = RenderFixtures.quarters();
      addTearDown(image.dispose);
      late BuildContext host;
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(platform),
          theme: ThemeData(platform: platform),
          home: Builder(
            builder: (context) {
              host = context;
              return const Text('the page');
            },
          ),
        ),
      );
      unawaited(
        MediaEditor.open(
          host,
          item: EditItem.photo(EditSource.image(image)),
          scenario: EditScenario.attach,
          files: FakeEditFiles(),
          encoder: FakePixelEncoder(),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byType(EditorBackdrop),
        isWindow ? findsOneWidget : findsNothing,
      );
      expect(find.text('the page'), isWindow ? findsOneWidget : findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
