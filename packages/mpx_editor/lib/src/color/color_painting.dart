import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/color/color_space.dart';
import 'package:mpx_editor/src/color/color_tokens.dart';

/// What the colour tools draw more than once.
@internal
abstract final class ColorPainting {
  /// The squares that show through a colour, over [rect], each [side] large.
  static void checker(
    Canvas canvas,
    Rect rect,
    ColorTokens tokens, {
    double side = 5,
  }) {
    canvas
      ..save()
      ..clipRect(rect)
      ..drawRect(rect, Paint()..color = tokens.checkerLight);
    final dark = Paint()..color = tokens.checkerDark;
    for (var row = 0; row * side < rect.height; row++) {
      for (var column = row % 2; column * side < rect.width; column += 2) {
        canvas.drawRect(
          rect.topLeft + Offset(column * side, row * side) & Size.square(side),
          dark,
        );
      }
    }
    canvas.restore();
  }

  /// A disc of [color]; one that is seen through is solid in its upper left
  /// half and shows the squares in the other.
  static void swatch(
    Canvas canvas,
    Offset center,
    double radius,
    EditColor color,
    ColorTokens tokens,
  ) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    if (color.alpha == 255) {
      canvas.drawCircle(center, radius, Paint()..color = Color(color.argb));
    } else {
      canvas
        ..save()
        ..clipPath(Path()..addOval(rect));
      checker(canvas, rect, tokens, side: radius / 2);
      canvas
        ..drawRect(rect, Paint()..color = Color(color.argb))
        ..drawArc(
          rect,
          3 / 4 * math.pi,
          math.pi,
          true,
          Paint()..color = Color(color.opaque.argb),
        )
        ..restore();
    }
    canvas.drawCircle(
      center,
      radius - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = tokens.swatchOutline,
    );
  }

  /// The colour of a mark over [color].
  static Color markOver(EditColor color, ColorTokens tokens) =>
      color.brightness > tokens.brightFrom && color.alpha > 127
      ? tokens.selectorOnLight
      : tokens.selectorOnDark;
}
