import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

void main() {
  // The page is dark at its left half and light at its right one.
  Future<ByteData> paint(
    WidgetTester tester, {
    required double share,
    Brightness brightness = Brightness.dark,
    EditorLook look = EditorLook.$Desktop,
  }) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: RepaintBoundary(
          key: key,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: ColoredBox(color: Color(0xFF204060))),
                  Expanded(child: ColoredBox(color: Color(0xFFE0E0E0))),
                ],
              ),
              EditOpening(
                share: AlwaysStoppedAnimation(share),
                child: EditorBackdrop(look: look),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final page =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    return (await tester.runAsync(() async {
      final image = await page.toImage();
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!;
    }))!;
  }

  // The colour in the middle of the height, 800 × 600.
  List<int> at(ByteData bytes, int x) => [
    for (var i = 0; i < 3; i++) bytes.getUint8((300 * 800 + x) * 4 + i),
  ];

  Matcher near(List<num> colour) =>
      pairwiseCompare<num, int>(colour, (a, b) => (a - b).abs() <= 2, 'near');

  List<double> tinted(List<int> page, ui.Color tint) => [
    for (final (index, it) in page.indexed)
      it * (1 - tint.a) + 255 * [tint.r, tint.g, tint.b][index] * tint.a,
  ];

  const dark = [0x20, 0x40, 0x60];
  const light = [0xE0, 0xE0, 0xE0];
  const tokens = EditorBackdropTokens();

  testWidgets('the page is under the tint of its theme, and blurred', (
    tester,
  ) async {
    for (final (brightness, tint) in [
      (Brightness.dark, tokens.tint),
      (Brightness.light, tokens.tintOverLight),
    ]) {
      final bytes = await paint(tester, share: 1, brightness: brightness);
      expect(at(bytes, 100), near(tinted(dark, tint)));
      expect(at(bytes, 700), near(tinted(light, tint)));
      // Where the halves meet the one goes over into the other.
      final [left, _, _] = at(bytes, 385);
      expect(left, greaterThan(at(bytes, 100).first + 5));
      expect(left, lessThan(at(bytes, 700).first - 5));
    }
  });

  testWidgets('gone it leaves the page as it is', (tester) async {
    final bytes = await paint(tester, share: 0);
    expect(at(bytes, 100), dark);
    expect(at(bytes, 700), light);
    expect(at(bytes, 399), dark);
  });

  testWidgets('on the way it is as much there as its share, over the dimmed '
      'page', (tester) async {
    final bytes = await paint(tester, share: 0.5);
    final dim = tokens.dim.a * tokens.dimCurve.transform(0.5);
    for (final (x, page) in [(100, dark), (700, light)]) {
      final there = tinted(page, tokens.tint);
      expect(
        at(bytes, x),
        near([
          for (final (index, it) in page.indexed)
            it * (1 - dim) * 0.5 + there[index] * 0.5,
        ]),
      );
    }
  });

  testWidgets('a host changes the tint', (tester) async {
    const preset = EditorLook.$Desktop;
    final look = preset.copyWith(
      tokens: preset.tokens.copyWith(
        window: const EditorWindowTokens(
          backdrop: EditorBackdropTokens(tint: Color(0xFFFF0000)),
        ),
      ),
    );
    final bytes = await paint(tester, share: 1, look: look);
    expect(at(bytes, 700), near([255, 0, 0]));
  });
}
