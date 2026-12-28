import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/color/color_labels.dart';
import 'package:mpx_editor/src/color/color_painting.dart';
import 'package:mpx_editor/src/color/color_palette.dart';
import 'package:mpx_editor/src/color/color_tokens.dart';
import 'package:mpx_editor/src/surface/editor_press.dart';

/// The colours of a [ColorPalette] in rows, or in one ([ColorLine.single]),
/// the chosen one with a ring.
class ColorLine extends StatelessWidget {
  /// Shows [palette].
  const ColorLine({
    required this.palette,
    required this.color,
    required this.onPicked,
    this.columns = 7,
    this.tokens = const ColorTokens(),
    this.labels = const ColorLabels(),
    super.key,
  });

  /// Shows [palette] in one row, the [color] in use at its end when it is none
  /// of them. Where there is no room for all, the last ones go, not that one.
  const ColorLine.single({
    required this.palette,
    required this.color,
    required this.onPicked,
    this.tokens = const ColorTokens(),
    this.labels = const ColorLabels(),
    super.key,
  }) : columns = null;

  /// The colours.
  final ColorPalette palette;

  /// The one in use; it need not be one of them.
  final EditColor color;

  /// Called with the colour that was tapped.
  final ValueChanged<EditColor> onPicked;

  /// How many are beside each other; null for one row.
  final int? columns;

  /// The look.
  final ColorTokens tokens;

  /// The words.
  final ColorLabels labels;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: palette,
    builder: (context, state, _) => LayoutBuilder(
      builder: (context, constraints) {
        final colors = this.columns == null
            ? _fitting(state.colors, constraints.maxWidth)
            : state.colors;
        final columns = this.columns ?? colors.length;
        final width = constraints.hasBoundedWidth
            ? (constraints.maxWidth / columns).clamp(0.0, tokens.swatch)
            : tokens.swatch;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var from = 0; from < colors.length; from += columns)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = from; i < from + columns; i++)
                    SizedBox.square(
                      dimension: width,
                      child: i < colors.length ? _swatch(colors[i]) : null,
                    ),
                ],
              ),
          ],
        );
      },
    ),
  );

  List<EditColor> _fitting(List<EditColor> colors, double width) {
    final all = [...colors, if (!colors.contains(color)) color];
    if (all.length * tokens.swatch <= width) return all;
    final kept = all.take(math.max(1, width ~/ tokens.swatch)).toList();
    if (!kept.contains(color)) kept.last = color;
    return kept;
  }

  Widget _swatch(EditColor swatch) => EditorPress(
    label: labels.nameOf(swatch),
    isSelected: swatch == color,
    onPressed: () => onPicked(swatch),
    child: TweenAnimationBuilder(
      tween: Tween<double>(end: swatch == color ? 1 : 0),
      duration: tokens.changes,
      builder: (context, ring, _) => CustomPaint(
        size: Size.infinite,
        painter: _SwatchPainter(color: swatch, ring: ring, tokens: tokens),
      ),
    ),
  );
}

class _SwatchPainter extends CustomPainter {
  _SwatchPainter({
    required this.color,
    required this.ring,
    required this.tokens,
  });

  final EditColor color;

  /// How far the ring is there, 0 to 1.
  final double ring;
  final ColorTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - tokens.swatchMargin;
    if (ring > 0) {
      canvas.drawCircle(
        center,
        radius - tokens.ring / 2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = tokens.ring
          // Black on black is no mark.
          ..color = Color.lerp(
            const Color(0x00000000),
            color.argb & 0xFFFFFF == 0
                ? tokens.selectorOnDark
                : Color(color.opaque.argb),
            ring,
          )!,
      );
    }
    ColorPainting.swatch(
      canvas,
      center,
      radius - (tokens.ring + tokens.ringGap) * ring,
      color,
      tokens,
    );
  }

  @override
  bool shouldRepaint(_SwatchPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.ring != ring ||
      oldDelegate.tokens != tokens;
}
