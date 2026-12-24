import 'dart:ui';

/// A landscape drawn in code, so the example ships no photograph: with a
/// level horizon and a sun, to see an angle and a circle by.
abstract final class DrawnPhoto {
  static const Size size = Size(1600, 1200);

  static Future<Image> image() async {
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
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(size.width.toInt(), size.height.toInt());
    } finally {
      picture.dispose();
    }
  }
}
