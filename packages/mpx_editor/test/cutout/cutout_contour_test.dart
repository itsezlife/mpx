import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/cutout/cutout_contour.dart';

/// A subject at (100, 50) whose pixels are in where [isIn] says.
SegmentedInstance _subject(
  int width,
  int height,
  bool Function(double x, double y) isIn,
) => SegmentedInstance(
  left: 100,
  top: 50,
  size: MediaDimensions(width, height),
  coverage: Uint8List.fromList([
    for (var y = 0; y < height; y++)
      for (var x = 0; x < width; x++) isIn(x + 0.5, y + 0.5) ? 255 : 0,
  ]),
);

void main() {
  test('a disc is one loop at its edge, small or reduced', () {
    for (final side in [60, 1000]) {
      final center = Offset(side / 2, side / 2);
      final radius = side * 0.4;
      final loops = CutoutContour.trace(
        _subject(
          side,
          side,
          (x, y) => (Offset(x, y) - center).distance < radius,
        ),
      );
      expect(loops, hasLength(1));
      for (final point in loops.single) {
        final far = (point - center - const Offset(100, 50)).distance;
        expect(far, closeTo(radius, side / 60), reason: '$side');
      }
    }
  });

  test('a hole is a hole, two parts are two loops, a speck is none', () {
    final loops = CutoutContour.trace(
      _subject(200, 100, (x, y) {
        final ring = (Offset(x, y) - const Offset(50, 50)).distance;
        final isSpeck = x > 190 && x < 192 && y > 10 && y < 12;
        return ring < 40 && ring > 20 || x > 120 && x < 170 || isSpeck;
      }),
    );
    expect(loops, hasLength(3));
    final path = CutoutContour.smooth(loops);
    const at = Offset(100, 50);
    expect(path.contains(at + const Offset(50, 50)), isFalse);
    expect(path.contains(at + const Offset(50, 20)), isTrue);
    expect(path.contains(at + const Offset(145, 50)), isTrue);
    expect(path.contains(at + const Offset(105, 50)), isFalse);
  });

  test('a subject up to its bounds closes at them', () {
    final loops = CutoutContour.trace(_subject(40, 30, (_, _) => true));
    final bounds = CutoutContour.smooth(loops).getBounds();
    expect(bounds.left, closeTo(100, 1));
    expect(bounds.right, closeTo(140, 1));
    expect(bounds.bottom, closeTo(80, 1));
  });
}
