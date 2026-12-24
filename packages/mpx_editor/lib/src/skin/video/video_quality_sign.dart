import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';

/// Two letters in a frame that say in which quality a video goes, and at its
/// corner how many lines the picture has.
class EditorVideoQualitySign extends StatelessWidget {
  /// The sign for a picture of [size].
  const EditorVideoQualitySign({
    required this.size,
    required this.look,
    super.key,
  });

  static const List<int> _lines = [144, 240, 360, 480, 720, 1080, 1440, 2160];

  /// What will be sent.
  final MediaDimensions size;

  /// The look.
  final EditorLook look;

  // The usual name of a size is that of the nearest usual one.
  static int _linesOf(MediaDimensions size) {
    final side = math.min(size.width, size.height);
    return _lines.reduce(
      (a, b) => math.log(a / side).abs() <= math.log(b / side).abs() ? a : b,
    );
  }

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels) = look;
    final lines = _linesOf(size);
    return CustomPaint(
      size: const Size(32, 28),
      painter: _SignPainter(
        letters: lines >= 720 ? labels.photoHd : labels.photoSd,
        badge: switch (lines) {
          2160 => '4K',
          1440 => '2K',
          _ => '$lines',
        },
        // A sign, not a text: as large as the glyphs beside it.
        style: DefaultTextStyle.of(context).style.merge(tokens.barButton),
        color: tokens.foreground,
      ),
    );
  }
}

class _SignPainter extends CustomPainter {
  const _SignPainter({
    required this.letters,
    required this.badge,
    required this.style,
    required this.color,
  });

  static const Size _frame = Size(21.33, 17.33);
  static const double _line = 1.33;
  static const double _badgeExtent = 9.33;

  final String letters;
  final String badge;
  final TextStyle style;
  final Color color;

  TextPainter _text(String text, double size, Color color) => TextPainter(
    text: TextSpan(
      text: text,
      style: style.copyWith(color: color, fontSize: size, height: 1),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final letters = _text(this.letters, 10.6, color);
    final badge = _text(this.badge, 7.6, const Color(0xFF000000));
    final center = size.center(Offset.zero) + const Offset(-1, 1);
    // The badge is cut out of the frame, and its number out of the badge.
    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: center,
          width: math.max(_frame.width, letters.width + 6),
          height: _frame.height,
        ),
        const Radius.circular(4),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _line
        ..color = color,
    );
    letters.paint(
      canvas,
      center - Offset(letters.width / 2, letters.height / 2),
    );
    final plate = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        size.width - badge.width - 3,
        0.5,
        badge.width + 3,
        _badgeExtent,
      ),
      const Radius.circular(2),
    );
    canvas
      ..drawRRect(plate.inflate(_line), Paint()..blendMode = BlendMode.clear)
      ..drawRRect(plate, Paint()..color = color)
      ..saveLayer(plate.outerRect, Paint()..blendMode = BlendMode.dstOut);
    badge.paint(
      canvas,
      plate.center - Offset(badge.width / 2, badge.height / 2),
    );
    canvas
      ..restore()
      ..restore();
    letters.dispose();
    badge.dispose();
  }

  @override
  bool shouldRepaint(_SignPainter oldDelegate) =>
      oldDelegate.letters != letters ||
      oldDelegate.badge != badge ||
      oldDelegate.style != style ||
      oldDelegate.color != color;
}
