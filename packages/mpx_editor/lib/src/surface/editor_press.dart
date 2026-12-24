import 'package:flutter/material.dart';
import 'package:mpx_editor/src/surface/editor_press_tokens.dart';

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
    this.radius = 24,
    this.fills = false,
    this.onHeld,
    super.key,
  });

  /// What screen readers say.
  final String label;

  /// Called for a tap; null when it cannot be tapped.
  final VoidCallback? onPressed;

  /// Whether it is the chosen one of several; null for a plain button.
  final bool? isSelected;

  /// How far the press shows around its middle.
  final double radius;

  /// Whether the press shows on all of [child], a row, instead of a circle.
  final bool fills;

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
    final EditorPress(:onPressed, :onHeld, :fills) = widget;
    final tokens = EditorPressScope.of(context);
    final isEnabled = onPressed != null;
    return Semantics(
      button: true,
      enabled: isEnabled,
      selected: widget.isSelected,
      label: widget.label,
      excludeSemantics: true,
      onTap: onPressed,
      onLongPress: onHeld,
      child: Material(
        type: MaterialType.transparency,
        child: InkResponse(
          onTap: onPressed,
          onLongPress: onHeld,
          radius: fills ? null : widget.radius,
          containedInkWell: fills,
          highlightShape: fills ? BoxShape.rectangle : BoxShape.circle,
          highlightColor: tokens.pressFill,
          splashColor: tokens.splash,
          hoverColor: tokens.hoverFill,
          splashFactory: switch (tokens.ripple) {
            null => null,
            _ when MediaQuery.maybeDisableAnimationsOf(context) ?? false =>
              NoSplash.splashFactory,
            final ripple => ripple,
          },
          mouseCursor: tokens.cursor,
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
        ),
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
