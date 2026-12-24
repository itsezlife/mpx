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
    child: Material(
      type: MaterialType.transparency,
      child: InkResponse(
        onTap: onPressed,
        radius: radius,
        highlightColor: const Color(0x1FFFFFFF),
        splashColor: const Color(0x1FFFFFFF),
        hoverColor: const Color(0x14FFFFFF),
        child: child,
      ),
    ),
  );
}
