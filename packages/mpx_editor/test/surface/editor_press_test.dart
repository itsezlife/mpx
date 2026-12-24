import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

const _white = Color(0xFFFFFFFF);

void main() {
  final icon = find.byIcon(Icons.star);

  Future<void> show(
    WidgetTester tester, {
    EditorPressTokens? tokens,
    bool isOn = false,
    bool isEnabled = true,
    EditorGlyph glyph = const EditorGlyph.icon(Icons.star),
  }) {
    final press = Center(
      child: EditorPress(
        label: 'Star',
        onPressed: isEnabled ? () {} : null,
        child: EditorGlyphView(glyph, color: _white, isOn: isOn),
      ),
    );
    return tester.pumpWidget(
      MaterialApp(
        home: tokens == null
            ? press
            : EditorPressScope(tokens: tokens, child: press),
      ),
    );
  }

  Future<TestGesture> hover(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byType(EditorPress)));
    await tester.pumpAndSettle();
    return mouse;
  }

  double seen(WidgetTester tester) => tester.widget<Icon>(icon).color!.a;

  // What is seen of a sign: at rest, under a pointer, on, turned off.
  for (final (name, tokens, rest, hovered, on, off) in [
    ('without a scope', null, 1.0, 1.0, 1.0, 0.4),
    ('on a desktop', EditorPressTokens.$Desktop, 0.85, 1.0, 1.0, 0.15),
  ]) {
    testWidgets('the sign $name', (tester) async {
      await show(tester, tokens: tokens);
      expect(seen(tester), closeTo(rest, 0.01));
      final mouse = await hover(tester);
      expect(seen(tester), closeTo(hovered, 0.01));
      await show(tester, tokens: tokens, isEnabled: false);
      expect(seen(tester), closeTo(off, 0.01));
      // It left while the button could do nothing.
      await mouse.moveTo(Offset.zero);
      await show(tester, tokens: tokens);
      expect(seen(tester), closeTo(rest, 0.01));
      await show(tester, tokens: tokens, isOn: true);
      expect(seen(tester), closeTo(on, 0.01));
    });
  }

  testWidgets('without a scope the ink and the pointer are as they were', (
    tester,
  ) async {
    await show(tester);
    final ink = tester.widget<InkResponse>(find.byType(InkResponse));
    expect(ink.highlightColor, const Color(0x1FFFFFFF));
    expect(ink.splashColor, const Color(0x1FFFFFFF));
    expect(ink.hoverColor, const Color(0x14FFFFFF));
    expect(ink.splashFactory, isNull);
    expect(ink.mouseCursor, WidgetStateMouseCursor.adaptiveClickable);
  });

  testWidgets('a desktop has the hand, and a ripple with an end', (
    tester,
  ) async {
    await show(tester, tokens: EditorPressTokens.$Desktop);
    await hover(tester);
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.click,
    );
    final finger = await tester.startGesture(tester.getCenter(icon));
    await tester.pump(kPressTimeout);
    await tester.pump(const Duration(milliseconds: 60));
    expect(
      Material.of(tester.element(icon)),
      paints
        // The plate of a press, which is not seen.
        ..circle(color: const Color(0x00000000))
        ..circle(color: const Color(0x18000000)),
    );
    await finger.up();
    await tester.pumpAndSettle();
    expect(
      Material.of(tester.element(icon)),
      isNot(paints..circle(color: const Color(0x18000000))),
    );
  });

  testWidgets('a sign that moves is told of the pointer and of its button', (
    tester,
  ) async {
    final told = <(bool, bool, double)>[];
    final glyph = EditorGlyph.animated((
      context, {
      required color,
      required size,
      required isOn,
      required isHovered,
    }) {
      told.add((isOn, isHovered, color.a));
      return SizedBox.square(dimension: size);
    });
    const tokens = EditorPressTokens(rest: 0.5);
    await show(tester, glyph: glyph, tokens: tokens);
    final (isOn, isHovered, alpha) = told.last;
    expect((isOn, isHovered), (false, false));
    expect(alpha, closeTo(0.5, 0.01));
    await hover(tester);
    expect(told.last, (false, true, 1.0));
    await show(tester, glyph: glyph, tokens: tokens, isOn: true);
    expect(told.last, (true, true, 1.0));
    expect(tester.getSize(find.byType(EditorGlyphView)), const Size.square(24));
  });
}
