import 'package:flutter/material.dart';

/// Something that is tapped: it shows the press, is read by screen readers as
/// a button named [label], and is not smaller to a finger than it looks.
class EditorPress extends StatelessWidget {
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

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onPressed != null,
    selected: isSelected,
    label: label,
    excludeSemantics: true,
    onTap: onPressed,
    onLongPress: onHeld,
    child: Material(
      type: MaterialType.transparency,
      child: InkResponse(
        onTap: onPressed,
        onLongPress: onHeld,
        radius: fills ? null : radius,
        containedInkWell: fills,
        highlightShape: fills ? BoxShape.rectangle : BoxShape.circle,
        highlightColor: const Color(0x1FFFFFFF),
        splashColor: const Color(0x1FFFFFFF),
        hoverColor: const Color(0x14FFFFFF),
        child: child,
      ),
    ),
  );
}
