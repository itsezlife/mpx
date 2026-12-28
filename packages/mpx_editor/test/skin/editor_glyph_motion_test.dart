import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

void main() {
  Future<void> show(
    WidgetTester tester,
    EditorGlyph glyph, {
    bool isStill = false,
  }) => tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(disableAnimations: isStill),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: EditorGlyphView(glyph, color: const Color(0xFFFFFFFF)),
        ),
      ),
    ),
  );

  EditorGlyph star({required bool isFilled}) => EditorDrawGlyphs.$Desktop
      .ofShape(PaintShapeKind.star, isFilled: isFilled);

  testWidgets('a shape is filled from its middle, over its outline, and '
      'emptied from where it is', (tester) async {
    double? opened() {
      final clip = find.byType(ClipPath);
      if (clip.evaluate().isEmpty) return null;
      final clipper = tester.widget<ClipPath>(clip).clipper!;
      return clipper.getClip(const Size.square(24)).getBounds().width / 2;
    }

    await show(tester, star(isFilled: false));
    expect(find.byIcon(Icons.star_outline_rounded), findsOneWidget);
    expect(opened(), isNull);

    await show(tester, star(isFilled: true));
    await tester.pump(const Duration(milliseconds: 80));
    expect(opened(), closeTo(6.5, 0.1));
    expect(find.byIcon(Icons.star_outline_rounded), findsOneWidget);
    await show(tester, star(isFilled: false));
    await tester.pump(const Duration(milliseconds: 80));
    expect(opened(), closeTo(3.25, 0.1));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.star_rounded), findsNothing);

    await show(tester, star(isFilled: true), isStill: true);
    await tester.pump();
    expect(find.byIcon(Icons.star_rounded), findsOneWidget);
    expect(find.byIcon(Icons.star_outline_rounded), findsNothing);
  });

  test('the presets of the phones change it at once', () {
    expect(
      const EditorDrawGlyphs().ofShape(PaintShapeKind.star, isFilled: true),
      const EditorGlyph.icon(Icons.star_rounded),
    );
  });

  testWidgets('the lines of a text slide to their side from where they are', (
    tester,
  ) async {
    final places = <double>[];
    Path build(double at) {
      places.add(at);
      return Path()..addRect(const Rect.fromLTWH(0, 0, 4, 4));
    }

    EditorGlyph at(double at) =>
        EditorGlyph.between(build, at: at, length: const Duration(seconds: 1));
    await show(tester, at(-1));
    expect(places.last, -1);
    await show(tester, at(1));
    await tester.pump(const Duration(milliseconds: 500));
    expect(places.last, closeTo(0, 0.01));
    await show(tester, at(-1));
    await tester.pump(const Duration(milliseconds: 100));
    expect(places.last, inExclusiveRange(-1, 0.01));
    await tester.pumpAndSettle();
    expect(places.last, -1);
    await show(tester, at(1), isStill: true);
    await tester.pump();
    expect(places.last, 1);
  });
}
