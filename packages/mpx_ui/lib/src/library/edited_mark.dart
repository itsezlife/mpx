import 'package:flutter/widgets.dart';

/// The mark of an edited item: a pencil, one outline on a 24-unit grid.
class EditedMark extends StatelessWidget {
  /// Creates the mark, [size] square.
  const EditedMark({required this.color, required this.size, super.key});

  /// The outline's colour.
  final Color color;

  /// Its side.
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    key: const ValueKey('mpx-mark-edited'),
    size: Size.square(size),
    painter: _Pencil(color),
  );
}

class _Pencil extends CustomPainter {
  const _Pencil(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / 24, size.height / 24)
      ..drawPath(
        Path()
          ..moveTo(4, 20)
          ..lineTo(5, 15.5)
          ..lineTo(16, 4.5)
          ..lineTo(19.5, 8)
          ..lineTo(8.5, 19)
          ..close()
          ..moveTo(13.5, 7)
          ..lineTo(17, 10.5),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Pencil oldDelegate) => oldDelegate.color != color;
}
