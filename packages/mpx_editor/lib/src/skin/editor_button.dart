import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';
import 'package:mpx_editor/src/skin/editor_tokens.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// A word on a bar, as high as the bar: an [EditorPress].
///
/// In a place that is too narrow the room beside the word goes first, then the
/// word gets smaller; it is never cut.
class EditorButton extends StatelessWidget {
  /// Creates the button; it is disabled without [onPressed].
  const EditorButton({
    required this.label,
    required this.tokens,
    required this.onPressed,
    this.isAccented = false,
    this.isOn,
    this.isCapital = false,
    this.padding = 12,
    super.key,
  });

  /// What it says.
  final String label;

  /// The look.
  final EditorTokens tokens;

  /// What it does; null while it can do nothing.
  final VoidCallback? onPressed;

  /// Whether it is the bar's main button, or marks something changed.
  final bool isAccented;

  /// Whether what it chooses is chosen; null for a button that only acts.
  final bool? isOn;

  /// Whether the word is shown in capitals; screen readers get [label].
  final bool isCapital;

  /// Beside the word, where there is room.
  final double padding;

  @override
  Widget build(BuildContext context) {
    final color = isAccented || (isOn ?? false)
        ? tokens.accent
        : tokens.foreground;
    return EditorPress(
      label: label,
      isSelected: isOn,
      shape: const EditorPressShape.word(),
      onPressed: onPressed,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: 44, minHeight: tokens.barExtent),
        child: _Yielding(
          padding: padding,
          child: Builder(
            builder: (context) => EditorWord(
              isCapital ? label.toUpperCase() : label,
              style: tokens.barButton.copyWith(
                color: EditorGlyphView.colorOf(
                  context,
                  color,
                  isOn: isAccented || (isOn ?? false),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A word in one line that gets smaller where it does not fit, instead of
/// being cut: names differ in length by language, and the text by the user.
class EditorWord extends StatelessWidget {
  /// Shows [text]; [style] merges over the text root.
  const EditorWord(
    this.text, {
    required this.style,
    this.alignment = AlignmentDirectional.center,
    super.key,
  });

  /// The word.
  final String text;

  /// How it looks.
  final TextStyle style;

  /// Where it stands in a place that is wider.
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: alignment,
    child: Text(
      text,
      maxLines: 1,
      softWrap: false,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
  );
}

/// A sign on a bar: an [EditorPress].
class EditorGlyphButton extends StatelessWidget {
  /// Creates the button; it is disabled without [onPressed].
  const EditorGlyphButton({
    required this.glyph,
    required this.label,
    required this.tokens,
    required this.onPressed,
    this.isAccented = false,
    this.isOn,
    this.isOpen,
    this.width = 48,
    this.height,
    super.key,
  });

  /// What is seen.
  final EditorGlyph glyph;

  /// What screen readers say.
  final String label;

  /// The look.
  final EditorTokens tokens;

  /// What it does; null while it can do nothing.
  final VoidCallback? onPressed;

  /// Whether it marks something changed.
  final bool isAccented;

  /// Whether what it chooses is chosen; null for a button that only acts.
  final bool? isOn;

  /// Whether what it opens is open, for screen readers; what is seen of it is
  /// around the button.
  final bool? isOpen;

  /// How wide it is.
  final double width;

  /// How high it is; as the bar when null.
  final double? height;

  @override
  Widget build(BuildContext context) {
    final color = isAccented || (isOn ?? false)
        ? tokens.accent
        : tokens.foreground;
    return EditorPress(
      label: label,
      isSelected: isOn ?? isOpen,
      onPressed: onPressed,
      shape: const EditorPressShape.circle(20),
      child: SizedBox(
        width: width,
        height: height ?? tokens.barExtent,
        child: Center(
          child: EditorGlyphView(
            glyph,
            color: color,
            isOn: isAccented || (isOn ?? false),
          ),
        ),
      ),
    );
  }
}

/// The rounded plate buttons lie on over the picture, with a hairline around
/// it.
class EditorPill extends StatelessWidget {
  /// Puts [child] on a plate.
  const EditorPill({
    required this.tokens,
    required this.child,
    this.fill,
    super.key,
  });

  /// The look.
  final EditorTokens tokens;

  /// Its colour; the tokens' when null.
  final Color? fill;

  /// What lies on it.
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _PillPainter(
      fill: fill ?? tokens.pill,
      top: fill == null ? tokens.pillEdgeTop : null,
      bottom: fill == null ? tokens.pillEdgeBottom : null,
    ),
    child: child,
  );
}

/// A row that scrolls when it is too long for its place, and stands in the
/// middle when it is not. Where it may choose its width it takes no more than
/// it needs.
class EditorStrip extends StatelessWidget {
  /// Shows [children].
  const EditorStrip({required this.children, super.key});

  /// What is in it.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Center(
    widthFactor: 1,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    ),
  );
}

class _PillPainter extends CustomPainter {
  const _PillPainter({
    required this.fill,
    required this.top,
    required this.bottom,
  });

  static const double _edge = 2 / 3;

  final Color fill;
  final Color? top;
  final Color? bottom;

  @override
  void paint(Canvas canvas, Size size) {
    final place = Offset.zero & size;
    final radius = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(place, radius),
      Paint()..color = fill,
    );
    if ((top, bottom) case (final top?, final bottom?)) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(place.deflate(_edge / 2), radius),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = _edge
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [top, bottom],
          ).createShader(place),
      );
    }
  }

  @override
  bool shouldRepaint(_PillPainter oldDelegate) =>
      oldDelegate.fill != fill ||
      oldDelegate.top != top ||
      oldDelegate.bottom != bottom;
}

/// Room on both sides of [child] that shrinks before the child does.
class _Yielding extends SingleChildRenderObjectWidget {
  const _Yielding({required this.padding, required super.child});

  final double padding;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderYielding(padding);

  @override
  void updateRenderObject(BuildContext context, _RenderYielding renderObject) =>
      renderObject.padding = padding;
}

class _RenderYielding extends RenderShiftedBox {
  _RenderYielding(this._padding) : super(null);

  // Left beside the word at the least.
  static const double _least = 6;

  double get padding => _padding;
  double _padding;
  set padding(double padding) {
    if (padding == _padding) return;
    _padding = padding;
    markNeedsLayout();
  }

  double get _kept => math.min(_least, _padding);

  BoxConstraints _inner(BoxConstraints constraints) =>
      constraints.loosen().deflate(EdgeInsets.symmetric(horizontal: _kept));

  Size _sizeFor(BoxConstraints constraints, Size child) =>
      constraints.constrain(Size(child.width + 2 * _padding, child.height));

  @override
  double computeMinIntrinsicWidth(double height) => 2 * _kept;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      child!.getMaxIntrinsicWidth(height) + 2 * _padding;

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _sizeFor(constraints, child!.getDryLayout(_inner(constraints)));

  @override
  void performLayout() {
    final child = this.child!
      ..layout(_inner(constraints), parentUsesSize: true);
    size = _sizeFor(constraints, child.size);
    (child.parentData! as BoxParentData).offset = Alignment.center.alongSize(
      Size(size.width - child.size.width, size.height - child.size.height),
    );
  }
}
