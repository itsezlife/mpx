import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

const _start = EditColor(0xFF0A84FF);

void main() {
  group('the line', () {
    testWidgets('shows every colour with its name, marks the chosen one, and '
        'gives the one that is tapped', (tester) async {
      final semantics = tester.ensureSemantics();
      final palette = ColorPalette();
      addTearDown(palette.dispose);
      final picked = <EditColor>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: ColorLine(
              palette: palette,
              color: _start,
              onPicked: picked.add,
            ),
          ),
        ),
      );

      expect(find.byType(EditorPress), findsNWidgets(14));
      expect(
        tester.getSemantics(find.bySemanticsLabel('Colour #0a84ff')),
        isSemantics(isButton: true, isSelected: true, hasTapAction: true),
      );
      await tester.tap(find.bySemanticsLabel('Colour #34c759'));
      expect(picked, const [EditColor(0xFF34C759)]);

      palette.take(const EditColor(0xFF008080));
      await tester.pump();
      expect(find.bySemanticsLabel('Colour #008080'), findsOneWidget);
      expect(find.byType(EditorPress), findsNWidgets(14));
      semantics.dispose();
    });

    testWidgets('fits a narrow place', (tester) async {
      final palette = ColorPalette();
      addTearDown(palette.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 200,
              child: ColorLine(
                palette: palette,
                color: _start,
                onPicked: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('the picker', () {
    late List<EditColor> heard;
    late List<ColorPick?> left;

    setUp(() {
      heard = [];
      left = [];
    });

    Future<void> open(
      WidgetTester tester, {
      bool hasEyedropper = true,
      ColorPickerTab tab = ColorPickerTab.grid,
      double textScale = 1,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(800, 600),
              textScaler: TextScaler.linear(textScale),
            ),
            child: EditorTextCheck.unrooted(
              Builder(
                builder: (context) => GestureDetector(
                  key: const Key('open'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () async => left.add(
                    await ColorPickerSheet.show(
                      context,
                      color: _start,
                      onChanged: heard.add,
                      hasEyedropper: hasEyedropper,
                      tab: tab,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.byType(ColorPickerSheet), findsOneWidget);
    }

    Rect table(WidgetTester tester) =>
        tester.getRect(find.byType(AspectRatio).first);

    testWidgets('has a text root in every tab', (tester) async {
      await open(tester);
      for (final name in const ['Spectrum', 'Sliders', 'Grid']) {
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
        EditorTextCheck.expectRooted(
          tester,
          within: find.byType(ColorPickerSheet),
        );
        for (final field in tester.widgetList<EditableText>(
          find.byType(EditableText),
        )) {
          expect(EditorTextRoot.isFallback(field.style), isFalse);
        }
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('its tabs and fields are taken 20 from their middle', (
      tester,
    ) async {
      await open(tester);
      await tester.tapAt(
        tester.getCenter(find.text('Sliders')) + const Offset(0, 20),
      );
      await tester.pumpAndSettle();
      expect(find.byType(EditableText), findsNWidgets(4));
      for (final away in const [Offset(0, 20), Offset(0, -20)]) {
        for (var i = 0; i < 4; i++) {
          final field = find.byType(TextField).at(i);
          await tester.tapAt(tester.getCenter(field) + away);
          await tester.pump();
          final text = find.descendant(
            of: field,
            matching: find.byType(EditableText),
          );
          expect(
            tester.widget<EditableText>(text).focusNode.hasFocus,
            isTrue,
            reason: 'field $i, $away',
          );
        }
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('gives each colour on the way, and the last one however it is '
        'closed', (tester) async {
      await open(tester);
      final place = table(tester);
      await tester.tapAt(place.topLeft + const Offset(5, 5));
      await tester.pump();
      expect(heard, const [EditColor(0xFFFFFFFF)]);
      final finger = await tester.startGesture(place.center);
      await finger.moveTo(place.topRight + const Offset(-5, 5));
      await finger.moveBy(const Offset(0, 1));
      await finger.up();
      await tester.pump();
      expect(heard.last, const EditColor(0xFF000000));

      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(left, const [ColorPick$Color(EditColor(0xFF000000))]);
    });

    testWidgets('goes to the picture where there is a still one', (
      tester,
    ) async {
      final eyedropper = find.bySemanticsLabel(
        'Take a colour from the picture',
      );
      await open(tester);
      await tester.tap(eyedropper);
      await tester.pumpAndSettle();
      expect(left.single, isA<ColorPick$Eyedropper>());

      await open(tester, hasEyedropper: false);
      expect(eyedropper, findsNothing);
    });

    testWidgets('a burst of taps on Done closes one route', (tester) async {
      await open(tester);
      final done = tester.getCenter(find.bySemanticsLabel('Done'));
      for (var i = 0; i < 4; i++) {
        await tester.tapAt(done);
      }
      await tester.pumpAndSettle();

      expect(left, const [ColorPick$Color(_start)]);
      expect(find.byKey(const Key('open')), findsOneWidget);
    });

    testWidgets('sliders, numbers and digits set the same colour', (
      tester,
    ) async {
      await open(tester, tab: ColorPickerTab.sliders);
      Finder field(int index) => find.byType(EditableText).at(index);
      String text(int index) =>
          tester.widget<EditableText>(field(index)).controller.text;
      expect(
        [for (var i = 0; i < 4; i++) text(i)],
        ['10', '132', '255', '0A84FF'],
      );

      await tester.enterText(field(0), '200');
      await tester.pumpAndSettle();
      expect(heard.last, const EditColor(0xFFC884FF));
      expect(text(3), 'C884FF');

      // Half typed digits are no colour, and stay as they are typed.
      await tester.enterText(field(3), '12345');
      await tester.pumpAndSettle();
      expect(text(3), '12345');
      expect(heard.last, const EditColor(0xFFC884FF));
      await tester.enterText(field(3), '123456');
      await tester.pumpAndSettle();
      expect(heard.last, const EditColor(0xFF123456));
      expect(text(0), '18');
    });

    testWidgets('a pick closes the keyboard, and closing does not bring it '
        'back', (tester) async {
      await open(tester, tab: ColorPickerTab.sliders);
      await tester.showKeyboard(find.byType(EditableText).first);
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(find.text('Grid'));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);

      await tester.tap(find.bySemanticsLabel('Done'));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('fits a phone on its side and large type', (tester) async {
      tester.view.physicalSize = const Size(1800, 1000);
      addTearDown(tester.view.reset);
      for (final tab in ColorPickerTab.values) {
        await open(tester, tab: tab, textScale: 1.6);
        expect(tester.takeException(), isNull, reason: tab.name);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });
}
