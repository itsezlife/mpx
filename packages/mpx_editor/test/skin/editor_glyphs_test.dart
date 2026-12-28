import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

void main() {
  const glyphs = EditorGlyphs();

  test('every tool and every blur has a sign', () {
    for (final tool in EditTool.values) {
      expect(glyphs.of(tool), isA<EditorGlyph>());
    }
    expect({
      for (final shape in [null, ...RegionalBlurShape.values])
        glyphs.ofBlur(shape),
    }, hasLength(3));
  });

  testWidgets('half transparent, a sign has no darker crossings', (
    tester,
  ) async {
    const key = ValueKey('sign');
    for (final glyph in [
      glyphs.frame,
      glyphs.curves,
      glyphs.blurOff,
      glyphs.erase,
      glyphs.outline,
    ]) {
      await tester.pumpWidget(
        Center(
          child: RepaintBoundary(
            key: key,
            child: EditorGlyphView(glyph, color: const Color(0x80FFFFFF)),
          ),
        ),
      );
      final image = await captureImage(tester.element(find.byKey(key)));
      final pixels = (await tester.runAsync(() => PixelImage.read(image)))!;
      image.dispose();
      var strongest = 0;
      for (var i = 3; i < pixels.rgba.length; i += 4) {
        if (pixels.rgba[i] > strongest) strongest = pixels.rgba[i];
      }
      expect(strongest, inInclusiveRange(110, 129));
    }
  });
}
