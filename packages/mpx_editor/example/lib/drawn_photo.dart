import 'dart:ui';

/// Pictures drawn in code, so the example ships no photograph.
abstract final class DrawnPhoto {
  static const Size size = Size(1600, 1200);

  /// A landscape with a level horizon and a sun, to see an angle and a circle
  /// by.
  static Future<Image> image() {
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawRect(
        Offset.zero & size,
        Paint()
          ..shader = Gradient.linear(Offset.zero, const Offset(0, 760), const [
            Color(0xFF3B6FB5),
            Color(0xFFF6C48F),
          ]),
      )
      ..drawCircle(
        const Offset(1130, 420),
        110,
        Paint()..color = const Color(0xFFFFF1C9),
      )
      ..drawRect(
        const Rect.fromLTRB(0, 760, 1600, 1200),
        Paint()..color = const Color(0xFF24506B),
      );
    for (final (peak, foot, color) in const [
      (Offset(420, 330), 520.0, Color(0xFF5B5F86)),
      (Offset(900, 480), 420.0, Color(0xFF454A70)),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(peak.dx, peak.dy)
          ..lineTo(peak.dx + foot, 760)
          ..lineTo(peak.dx - foot, 760)
          ..close(),
        Paint()..color = color,
      );
    }
    return _finish(recorder);
  }

  /// The balls of [objects]: their centres and radii.
  static const List<(Offset, double)> balls = [
    (Offset(480, 520), 300),
    (Offset(1190, 760), 230),
  ];

  /// Two shaded balls on a plain ground, which a system's model takes for
  /// objects: to cut one out.
  static Future<Image> objects() {
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawColor(const Color(0xFFD9E0E6), BlendMode.src);
    for (final (centre, radius) in balls) {
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..shader = Gradient.radial(
            centre - Offset(radius / 3, radius / 3),
            radius * 1.4,
            const [Color(0xFFFF9980), Color(0xFFB31A0D)],
          ),
      );
    }
    return _finish(recorder);
  }

  static Future<Image> _finish(PictureRecorder recorder) async {
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(size.width.toInt(), size.height.toInt());
    } finally {
      picture.dispose();
    }
  }
}
