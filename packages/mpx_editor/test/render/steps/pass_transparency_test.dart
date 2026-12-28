import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

import '../render_fixtures.dart';
import 'pass_references.dart';

void main() {
  final parts = <String, AdjustPart>{
    for (final tool in const [
      AdjustTool.skin,
      AdjustTool.enhance,
      AdjustTool.sharpen,
    ])
      tool.name: AdjustPart(values: {tool: 1}),
    'curves': AdjustPart(
      curves: ToneCurves(all: ToneCurve(const [0.3, 0.4, 0.6, 0.8, 1])),
    ),
    'blur': AdjustPart(
      blur: RegionalBlur(
        shape: RegionalBlurShape.radial,
        centerX: 0.5,
        centerY: 0.5,
        size: 0.3,
        falloff: 0.1,
        angle: EditAngle.zero,
        intensity: 0.2,
      ),
    ),
  };

  for (final MapEntry(key: name, value: part) in parts.entries) {
    test('$name: clear stays clear and lends no colour', () async {
      final pixels = await PassFixtures.still(
        part,
        paint: (canvas) => canvas.drawRect(
          const ui.Rect.fromLTWH(0, 0, 80, 120),
          ui.Paint()
            ..isAntiAlias = false
            ..color = const ui.Color(0xFFB08060),
        ),
      );

      expect(pixels.at(155, 60), [0, 0, 0, 0]);
      // The last opaque column next to nothing is what it is far from it, or
      // the same colour with less alpha: no dark rim.
      final [r, g, b, a] = pixels.at(79, 4);
      final [fr, fg, fb, _] = pixels.at(12, 4);
      expect(r * 255 / a, closeTo(fr, 12));
      expect(g * 255 / a, closeTo(fg, 12));
      expect(b * 255 / a, closeTo(fb, 12));
    });
  }
}
