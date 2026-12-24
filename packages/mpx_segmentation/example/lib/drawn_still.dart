import 'dart:ui';

import 'package:mpx_core/mpx_core.dart';

/// Stills drawn in code, so the example ships no photograph: shaded balls on
/// a plain ground, which the system's model takes for subjects.
abstract final class DrawnStill {
  static const int width = 640;
  static const int height = 480;

  /// The balls: their centres and radii.
  static const List<({int x, int y, int radius})> balls = [
    (x: 160, y: 180, radius: 100),
    (x: 470, y: 280, radius: 90),
  ];

  /// The first [count] of [balls] on the ground; 0 is the bare ground.
  static Future<Image> image(int count) async {
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawColor(const Color(0xFFD9E0E6), BlendMode.src);
    for (final (:x, :y, :radius) in balls.take(count)) {
      final centre = Offset(x.toDouble(), y.toDouble());
      final r = radius.toDouble();
      canvas.drawCircle(
        centre,
        r,
        Paint()
          ..shader = Gradient.radial(
            centre - Offset(r / 3, r / 3),
            r * 1.4,
            const [Color(0xFFFF9980), Color(0xFFB31A0D)],
          ),
      );
    }
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(width, height);
    } finally {
      picture.dispose();
    }
  }

  /// [image] as the pixels a segmenter takes.
  static Future<PixelImage> pixels(int count) async {
    final drawn = await image(count);
    try {
      return await PixelImage.read(drawn);
    } finally {
      drawn.dispose();
    }
  }
}
