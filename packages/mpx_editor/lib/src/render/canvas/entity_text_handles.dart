import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// The selection handles of a field that is shown scaled and turned: the
/// platform's, as large as anywhere, and dragged by where the finger is on
/// the screen.
///
/// The framework lays handles out in the field's own units, so in a field
/// shown at a tenth they would be a tenth of their size. And it follows a drag
/// by its height on the screen alone, which is not the line in a turned field.
///
/// Internal to the text field.
@internal
@immutable
class EntityTextHandles extends TextSelectionControls
    with TextSelectionHandleControls {
  /// Shows the handles [of] a platform for [editable], seen at [scale].
  EntityTextHandles({
    required this.of,
    required this.scale,
    required this.editable,
  });

  /// The least side of what takes a finger, as seen.
  static const double _least = 44;

  /// The platform's handles.
  final TextSelectionControls of;

  /// Logical pixels for one of the field's units.
  final double scale;

  /// The field.
  final GlobalKey<EditableTextState> editable;

  // The handle as seen and what is added on each side for a finger.
  (Size, EdgeInsets) _seen(double lineHeight) {
    final size = of.getHandleSize(lineHeight * scale);
    if (size.isEmpty) return (size, EdgeInsets.zero);
    return (
      size,
      EdgeInsets.symmetric(
        horizontal: math.max(0, _least - size.width) / 2,
        vertical: math.max(0, _least - size.height) / 2,
      ),
    );
  }

  @override
  Size getHandleSize(double textLineHeight) {
    final (size, around) = _seen(textLineHeight);
    return around.inflateSize(size) / scale;
  }

  @override
  Offset getHandleAnchor(TextSelectionHandleType type, double textLineHeight) {
    final (_, around) = _seen(textLineHeight);
    final anchor = of.getHandleAnchor(type, textLineHeight * scale);
    return (anchor + around.topLeft) / scale;
  }

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textLineHeight, [
    VoidCallback? onTap,
  ]) {
    final (size, around) = _seen(textLineHeight);
    if (size.isEmpty) return const SizedBox.shrink();
    return SizedBox.fromSize(
      size: around.inflateSize(size) / scale,
      child: FittedBox(
        child: _HandleDrag(
          editable: editable,
          child: Padding(
            padding: around,
            child: SizedBox.fromSize(
              size: size,
              child: of.buildHandle(
                context,
                type,
                textLineHeight * scale,
                onTap,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // An editable makes its handles and its menu anew for other controls.
  @override
  bool operator ==(Object other) =>
      other is EntityTextHandles &&
      other.of == of &&
      other.scale == scale &&
      other.editable == editable;

  @override
  int get hashCode => Object.hash(of, scale, editable);

  /// [menu] upright and in the screen's own size. The framework ties a menu to
  /// its field, and would scale and turn it with it.
  static Widget asOnScreen(EditableTextState state, Widget menu) {
    final field = state.context.findRenderObject()! as RenderBox;
    final toScreen = field.getTransformTo(null);
    final origin = field.localToGlobal(Offset.zero);
    return Transform(
      // What the framework does to a menu, the other way round: it moves it by
      // the field's origin and then puts it where the field is.
      transform: Matrix4.translationValues(origin.dx, origin.dy, 0)
        ..multiply(Matrix4.inverted(toScreen)),
      child: menu,
    );
  }

  /// Where the menu of [state]'s selection goes on the screen: over the
  /// upright rectangle around it, or under; or at the click that asked for it.
  static TextSelectionToolbarAnchors menuAnchors(EditableTextState state) {
    final field = state.renderEditable;
    if (field.lastSecondaryTapDownPosition case final click?) {
      return TextSelectionToolbarAnchors(primaryAnchor: click);
    }
    final ends = field.getEndpointsForSelection(
      state.textEditingValue.selection,
    );
    final up = Offset(0, field.preferredLineHeight);
    final corners = [
      for (final TextSelectionPoint(:point) in ends) ...[
        field.localToGlobal(point),
        field.localToGlobal(point - up),
      ],
    ];
    final around = Rect.fromLTRB(
      corners.map((corner) => corner.dx).reduce(math.min),
      corners.map((corner) => corner.dy).reduce(math.min),
      corners.map((corner) => corner.dx).reduce(math.max),
      corners.map((corner) => corner.dy).reduce(math.max),
    );
    return TextSelectionToolbarAnchors(
      primaryAnchor: around.topCenter,
      secondaryAnchor: around.bottomCenter,
    );
  }
}

/// Moves the end of the selection a handle belongs to. It is under the
/// framework's own drag, so it gets the finger first.
class _HandleDrag extends StatefulWidget {
  const _HandleDrag({required this.editable, required this.child});

  final GlobalKey<EditableTextState> editable;
  final Widget child;

  @override
  State<_HandleDrag> createState() => _HandleDragState();
}

class _HandleDragState extends State<_HandleDrag> {
  // The other end, which stays; the caret's handle has none.
  int? _fixed;
  bool _isStart = false;
  Offset _toLine = Offset.zero;

  void _start(DragStartDetails details) {
    final state = widget.editable.currentState;
    if (state == null) return;
    final field = state.renderEditable;
    final selection = state.textEditingValue.selection;
    Offset lineAt(int offset) => field.localToGlobal(
      field.getLocalRectForCaret(TextPosition(offset: offset)).center,
    );
    // A handle hangs from its own end, so the nearer one is it.
    final (start, end) = (lineAt(selection.start), lineAt(selection.end));
    final finger = details.globalPosition;
    _isStart = (finger - start).distance < (finger - end).distance;
    _fixed = selection.isCollapsed
        ? null
        : _isStart
        ? selection.end
        : selection.start;
    _toLine = (_isStart ? start : end) - finger;
    state.hideToolbar(false);
  }

  void _update(DragUpdateDetails details) {
    final state = widget.editable.currentState;
    if (state == null) return;
    final value = state.textEditingValue;
    final offset = state.renderEditable
        .getPositionForPoint(details.globalPosition + _toLine)
        .offset;
    final fixed = _fixed;
    // The ends do not pass each other.
    if (fixed != null && (_isStart ? offset >= fixed : offset <= fixed)) return;
    final selection = fixed == null
        ? TextSelection.collapsed(offset: offset)
        : TextSelection(
            baseOffset: math.min(fixed, offset),
            extentOffset: math.max(fixed, offset),
          );
    if (selection == value.selection) return;
    state.userUpdateTextEditingValue(
      value.copyWith(selection: selection),
      SelectionChangedCause.drag,
    );
  }

  void _end(DragEndDetails details) {
    final state = widget.editable.currentState;
    if (state != null && !state.textEditingValue.selection.isCollapsed) {
      state.showToolbar();
    }
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.translucent,
    gestures: {
      PanGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<PanGestureRecognizer>(
            () => PanGestureRecognizer(
              debugOwner: this,
              // A mouse selects in the text itself.
              supportedDevices: const {
                PointerDeviceKind.touch,
                PointerDeviceKind.stylus,
                PointerDeviceKind.unknown,
              },
            ),
            (recognizer) => recognizer
              // From where the finger came down, which tells whose handle.
              ..dragStartBehavior = DragStartBehavior.down
              ..onStart = _start
              ..onUpdate = _update
              ..onEnd = _end,
          ),
    },
    child: widget.child,
  );
}
