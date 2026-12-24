import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// A bar of the window form, round at its ends, with even gaps between its
/// [children].
///
/// Children at mirrored places have the room of the wider one, so that what is
/// in the middle stands in the middle; where that does not fit each has its
/// own. Where even that is too much they get narrower, down to what they need
/// at the least.
class EditorWindowBar extends StatelessWidget {
  /// Puts [children] on a bar.
  const EditorWindowBar({
    required this.look,
    required this.children,
    super.key,
  });

  /// The look.
  final EditorLook look;

  /// The buttons, from the bar's start to its end.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => EditorWindowPlate(
    look: look,
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: look.tokens.window.wordScale,
      child: _Spread(
        textDirection: Directionality.of(context),
        children: children,
      ),
    ),
  );
}

/// The plate of a bar, or of controls that are higher than one.
class EditorWindowPlate extends StatelessWidget {
  /// Puts [child] on a plate.
  const EditorWindowPlate({
    required this.look,
    required this.child,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  /// The look.
  final EditorLook look;

  /// Around [child].
  final EdgeInsets padding;

  /// What lies on it.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(look.tokens.window.barRadius);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: look.tokens.barFill,
        borderRadius: radius,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// A word on a bar of the window form, as it is written: it leaves a tool, or
/// the editor. Under a pointer it has a plate.
class EditorWindowWord extends StatelessWidget {
  /// Creates the button; it is disabled without [onPressed].
  const EditorWindowWord({
    required this.label,
    required this.look,
    required this.onPressed,
    this.isMain = false,
    super.key,
  });

  /// What it says.
  final String label;

  /// The look.
  final EditorLook look;

  /// What it does; null while it can do nothing.
  final VoidCallback? onPressed;

  /// Whether it keeps what was done: in the accent.
  final bool isMain;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens) = look;
    final window = tokens.window;
    return Padding(
      padding: EdgeInsets.all(window.wordInset),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(tokens.barExtent),
        child: EditorPress(
          label: label,
          shape: const EditorPressShape.row(),
          onPressed: onPressed,
          child: Builder(
            builder: (context) => ColoredBox(
              color: EditorPress.stateOf(context)?.isHovered ?? false
                  ? window.wordHover
                  : const Color(0x00000000),
              child: _Room(
                most: window.wordSide,
                least: window.leastWordSide,
                child: EditorWord(
                  label,
                  style: window.word.copyWith(
                    color: EditorGlyphView.colorOf(
                      context,
                      isMain ? tokens.accent : tokens.foreground,
                      // A word is as bright as it gets.
                      isOn: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A sign on a bar of the window form.
class EditorWindowGlyph extends StatelessWidget {
  /// Creates the button; it is disabled without [onPressed].
  const EditorWindowGlyph({
    required this.glyph,
    required this.label,
    required this.look,
    required this.onPressed,
    this.size,
    this.isOn,
    super.key,
  });

  /// What is seen.
  final EditorGlyph glyph;

  /// What screen readers say.
  final String label;

  /// The look.
  final EditorLook look;

  /// What it does; null while it can do nothing.
  final VoidCallback? onPressed;

  /// The side of the sign; the look's `glyph` when null.
  final double? size;

  /// Whether what it is for is on, in the accent then; null for a button that
  /// only acts.
  final bool? isOn;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens) = look;
    final window = tokens.window;
    final isOn = this.isOn ?? false;
    final size = this.size ?? window.glyph;
    return EditorPress(
      label: label,
      isSelected: this.isOn,
      shape: EditorPressShape.circle(window.pressRadius),
      onPressed: onPressed,
      child: SizedBox(
        height: tokens.barExtent,
        child: _Room(
          most: (window.button - size) / 2,
          least: (window.leastButton - size) / 2,
          child: EditorGlyphView(
            glyph,
            color: isOn ? tokens.accent : tokens.foreground,
            size: size,
            isOn: isOn,
          ),
        ),
      ),
    );
  }
}

/// Room at both sides of [child]: [most] of it, and down to [least] where the
/// bar is full.
class _Room extends SingleChildRenderObjectWidget {
  const _Room({required this.most, required this.least, required super.child});

  final double most;
  final double least;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderRoom(most, least);

  @override
  void updateRenderObject(BuildContext context, _RenderRoom renderObject) =>
      renderObject.set(most, least);
}

class _RenderRoom extends RenderShiftedBox {
  _RenderRoom(this._most, this._least) : super(null);

  double _most;
  double _least;

  void set(double most, double least) {
    if (most == _most && least == _least) return;
    _most = most;
    _least = least;
    markNeedsLayout();
  }

  double _widthOf(double height, double side) =>
      child!.getMaxIntrinsicWidth(height) + 2 * math.max(0, side);

  @override
  double computeMinIntrinsicWidth(double height) => _widthOf(height, _least);

  @override
  double computeMaxIntrinsicWidth(double height) => _widthOf(height, _most);

  // A child that is too wide even so gets smaller, as a word does.
  BoxConstraints _inner(Size size) => BoxConstraints(
    maxWidth: math.max(0, size.width - 2 * math.max(0, _least)),
    maxHeight: size.height,
  );

  Size _sizeFor(BoxConstraints constraints) => constraints.constrain(
    Size(computeMaxIntrinsicWidth(double.infinity), constraints.maxHeight),
  );

  @override
  Size computeDryLayout(BoxConstraints constraints) => _sizeFor(constraints);

  @override
  void performLayout() {
    size = _sizeFor(constraints);
    final child = this.child!..layout(_inner(size), parentUsesSize: true);
    (child.parentData! as BoxParentData).offset = Alignment.center.alongOffset(
      size - child.size as Offset,
    );
  }
}

/// See [EditorWindowBar].
class _Spread extends MultiChildRenderObjectWidget {
  const _Spread({required this.textDirection, required super.children});

  final TextDirection textDirection;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSpread(textDirection);

  @override
  void updateRenderObject(BuildContext context, _RenderSpread renderObject) =>
      renderObject.textDirection = textDirection;
}

class _SpreadData extends ContainerBoxParentData<RenderBox> {}

class _RenderSpread extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SpreadData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SpreadData> {
  _RenderSpread(this._textDirection);

  TextDirection get textDirection => _textDirection;
  TextDirection _textDirection;
  set textDirection(TextDirection textDirection) {
    if (textDirection == _textDirection) return;
    _textDirection = textDirection;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SpreadData) child.parentData = _SpreadData();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  static double _sum(List<double> widths) =>
      widths.fold(0, (sum, width) => sum + width);

  // How wide each is in [width]: as it likes to be, or as much between that
  // and its least as there is, or less than that.
  static List<double> _widthsOf(List<RenderBox> children, double width) {
    final most = [
      for (final child in children) child.getMaxIntrinsicWidth(double.infinity),
    ];
    final whole = _sum(most);
    if (whole <= width) return most;
    final least = [
      for (final child in children) child.getMinIntrinsicWidth(double.infinity),
    ];
    final tight = _sum(least);
    if (tight >= width) return [for (final it in least) it * width / tight];
    final share = (width - tight) / (whole - tight);
    return [
      for (final (index, it) in least.indexed) it + (most[index] - it) * share,
    ];
  }

  @override
  void performLayout() {
    size = constraints.biggest;
    final children = getChildrenAsList();
    if (children.isEmpty) return;
    final widths = _widthsOf(children, size.width);
    final last = children.length - 1;
    var places = [
      for (final (index, width) in widths.indexed)
        math.max(width, widths[last - index]),
    ];
    if (_sum(places) > size.width) places = widths;
    final gap = last == 0 ? 0.0 : (size.width - _sum(places)) / last;
    var start = last == 0 ? (size.width - places.first) / 2 : 0.0;
    for (final (index, child) in children.indexed) {
      child.layout(
        BoxConstraints.tightFor(width: widths[index], height: size.height),
      );
      // Those of the second half end where their place does.
      final shift = 2 * index > last ? places[index] - widths[index] : 0.0;
      final x = start + shift;
      (child.parentData! as _SpreadData).offset = Offset(
        textDirection == TextDirection.ltr ? x : size.width - x - widths[index],
        0,
      );
      start += places[index] + gap;
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
