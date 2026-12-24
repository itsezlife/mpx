import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mpx_editor/src/skin/draw/draw_actions.dart';

/// Holds the size of the brush or the text, without a widget: whether its
/// control is open, and what a finger or a pointer sets.
///
/// A size on its way shows and is no step; [letGo] makes the step.
final class EditorDrawSizeController extends ChangeNotifier {
  /// Holds the size of [actions].
  EditorDrawSizeController(this.actions);

  /// How far one step of a screen reader goes.
  static const double step = 0.1;

  /// What it sets.
  EditorDrawActions actions;

  // Where the hand is, not where the size stopped at an end.
  double? _held;
  bool _isNear = false;

  /// Whether the control is open: a pointer is near it, or it is held.
  bool get isOpen => _isNear || isHeld;

  /// Whether it is held.
  bool get isHeld => _held != null;

  /// Whether a pointer that holds nothing is near.
  bool get isNear => _isNear;
  set isNear(bool value) {
    if (value == _isNear) return;
    _isNear = value;
    notifyListeners();
  }

  /// Takes hold: of the size as it is, or [at] the size under the pointer,
  /// which is set. Nothing while there is no size.
  void hold({double? at}) {
    final size = actions.size;
    if (size == null) return;
    _held = size;
    if (at != null) moveTo(at);
    notifyListeners();
  }

  /// Moves what is held [by] a share of the way. Past an end it is as far as
  /// the hand, which has to come back first.
  void moveBy(double by) {
    if (_held case final held?) moveTo(held + by);
  }

  /// Moves what is held [to] a size.
  void moveTo(double to) {
    if (_held == null) return;
    _held = to;
    actions.setSize(to, isDone: false);
  }

  /// Ends the hold and keeps the size.
  void letGo() {
    final held = _held;
    if (held == null) return;
    _held = null;
    actions.setSize(held);
    notifyListeners();
  }

  /// Ends the hold; nothing was set: a tap, or a touch another gesture took.
  void drop() {
    if (_held == null) return;
    _held = null;
    notifyListeners();
  }

  /// Releases it. What is held stays set.
  @override
  void dispose() {
    if (_held case final held?) {
      // Not at once: what listens may not be built now.
      scheduleMicrotask(() {
        if (!actions.surface.isOver) actions.setSize(held);
      });
    }
    super.dispose();
  }
}

/// Reads the size of [actions] to screen readers as a slider, around the
/// control that shows it.
class EditorDrawSizeSemantics extends StatelessWidget {
  /// Creates the slider.
  const EditorDrawSizeSemantics({
    required this.actions,
    required this.size,
    required this.label,
    required this.child,
    super.key,
  });

  /// What it sets.
  final EditorDrawActions actions;

  /// The size now.
  final double size;

  /// The word for it.
  final String label;

  /// The control.
  final Widget child;

  static String _percent(double size) => '${(size * 100).round()}%';

  @override
  Widget build(BuildContext context) {
    const step = EditorDrawSizeController.step;
    return Semantics(
      slider: true,
      label: label,
      value: _percent(size),
      increasedValue: _percent(math.min(1, size + step)),
      decreasedValue: _percent(math.max(0, size - step)),
      onIncrease: () => actions.setSize(size + step),
      onDecrease: () => actions.setSize(size - step),
      child: child,
    );
  }
}
