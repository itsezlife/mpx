import 'package:flutter/material.dart';
import 'package:mpx_editor/src/surface/editor_press_tokens.dart';

/// Where a press shows on an [EditorPress].
@immutable
sealed class EditorPressShape {
  const EditorPressShape();

  /// In a circle around the middle: a sign.
  const factory EditorPressShape.circle([double? radius]) =
      EditorPressShape$Circle;

  /// On all of it, a row of a list.
  const factory EditorPressShape.row() = EditorPressShape$Row;

  /// On all of it with corners, as a circle would cut through the letters.
  const factory EditorPressShape.word() = EditorPressShape$Word;
}

/// [EditorPressShape.circle].
final class EditorPressShape$Circle extends EditorPressShape {
  /// A circle of [radius].
  const EditorPressShape$Circle([this.radius]);

  /// How far it reaches; null for the look's (`EditorPressTokens.radius`).
  final double? radius;

  @override
  bool operator ==(Object other) =>
      other is EditorPressShape$Circle && other.radius == radius;

  @override
  int get hashCode => radius.hashCode;
}

/// [EditorPressShape.row].
final class EditorPressShape$Row extends EditorPressShape {
  /// All of a row.
  const EditorPressShape$Row();
}

/// [EditorPressShape.word].
final class EditorPressShape$Word extends EditorPressShape {
  /// All of a word, with corners.
  const EditorPressShape$Word();
}

/// Something that is tapped: it shows the press, is read by screen readers as
/// a button named [label], and is not smaller to a finger than it looks.
///
/// Its look is the [EditorPressScope]'s. What is in it learns with
/// [stateOf] whether a pointer is over it.
class EditorPress extends StatefulWidget {
  /// Creates the button around [child].
  const EditorPress({
    required this.label,
    required this.onPressed,
    required this.child,
    this.isSelected,
    this.shape = const EditorPressShape.circle(),
    this.onHeld,
    super.key,
  });

  /// What screen readers say.
  final String label;

  /// Called for a tap; null when it cannot be tapped.
  final VoidCallback? onPressed;

  /// Whether it is the chosen one of several; null for a plain button.
  final bool? isSelected;

  /// Where the press shows.
  final EditorPressShape shape;

  /// Called for a finger that rests on it.
  final VoidCallback? onHeld;

  /// What is seen.
  final Widget child;

  /// Whether the button around [context] can do something now, and whether a
  /// pointer is over it; null outside of one. [context] is rebuilt when that
  /// changes.
  static ({bool isEnabled, bool isHovered})? stateOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PressState>()?.state;

  @override
  State<EditorPress> createState() => _EditorPressState();
}

class _EditorPressState extends State<EditorPress> {
  bool _isHovered = false;

  void _hover(bool isHovered) => setState(() => _isHovered = isHovered);

  @override
  Widget build(BuildContext context) {
    final EditorPress(:onPressed, :onHeld) = widget;
    final tokens = EditorPressScope.of(context);
    final (radius, corners, splash) = switch (widget.shape) {
      EditorPressShape$Circle(:final radius) => (
        radius ?? tokens.radius,
        0.0,
        tokens.splash,
      ),
      EditorPressShape$Row() => (null, 0.0, tokens.splash),
      EditorPressShape$Word() => (null, tokens.wordCorners, tokens.wordSplash),
    };
    final isEnabled = onPressed != null;
    final press = EditorPressFeedback(
      onPressed: onPressed,
      onHeld: onHeld,
      radius: radius,
      corners: corners,
      splash: splash,
      tokens: tokens,
      // Not the ink's own word for it: that says nothing of a pointer that
      // leaves a button which can do nothing.
      child: MouseRegion(
        opaque: false,
        onEnter: (_) => _hover(true),
        onExit: (_) => _hover(false),
        child: _PressState(
          state: (isEnabled: isEnabled, isHovered: isEnabled && _isHovered),
          child: widget.child,
        ),
      ),
    );
    return Semantics(
      button: true,
      enabled: isEnabled,
      selected: widget.isSelected,
      label: widget.label,
      excludeSemantics: true,
      onTap: onPressed,
      onLongPress: onHeld,
      child: switch (tokens.builder) {
        final builder? => builder(context, press),
        null => _Ink(press),
      },
    );
  }
}

/// The editor's own effect.
class _Ink extends StatelessWidget {
  const _Ink(this.press);

  final EditorPressFeedback press;

  @override
  Widget build(BuildContext context) {
    final EditorPressFeedback(:radius, :corners, :tokens) = press;
    final isStill = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Material(
      type: MaterialType.transparency,
      child: InkResponse(
        onTap: press.onPressed,
        onLongPress: press.onHeld,
        radius: radius,
        containedInkWell: radius == null,
        highlightShape: radius == null ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: BorderRadius.circular(corners),
        highlightColor: tokens.pressFill,
        splashColor: press.splash,
        hoverColor: tokens.hoverFill,
        // The theme's own is drawn on a square around the circle.
        splashFactory: isStill ? NoSplash.splashFactory : tokens.ripple,
        mouseCursor: tokens.cursor,
        child: press.child,
      ),
    );
  }
}

class _PressState extends InheritedWidget {
  const _PressState({required this.state, required super.child});

  final ({bool isEnabled, bool isHovered}) state;

  @override
  bool updateShouldNotify(_PressState oldWidget) => oldWidget.state != state;
}
