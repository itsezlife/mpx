import 'package:flutter/material.dart';
import 'package:mpx_editor/src/skin/editor_tokens.dart';

/// A word on a bar: as high as the bar, with the press feedback of `Material`.
class EditorButton extends StatelessWidget {
  /// Creates the button; it is disabled without [onPressed].
  const EditorButton({
    required this.label,
    required this.tokens,
    required this.onPressed,
    this.isAccented = false,
    this.isOn,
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

  /// Beside the word.
  final double padding;

  @override
  Widget build(BuildContext context) {
    final color = isAccented || (isOn ?? false)
        ? tokens.accent
        : tokens.foreground;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      selected: isOn,
      child: InkWell(
        onTap: onPressed,
        splashColor: color.withValues(alpha: 0.16),
        highlightColor: color.withValues(alpha: 0.08),
        hoverColor: color.withValues(alpha: 0.06),
        focusColor: color.withValues(alpha: 0.12),
        child: Container(
          constraints: BoxConstraints(
            minWidth: 44,
            minHeight: tokens.barExtent,
          ),
          padding: EdgeInsets.symmetric(horizontal: padding),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            style: DefaultTextStyle.of(context).style
                .merge(tokens.barButton)
                .copyWith(
                  color: onPressed == null
                      ? color.withValues(alpha: 0.4)
                      : color,
                ),
          ),
        ),
      ),
    );
  }
}

/// A row that scrolls when it is too long for its place, and stands in the
/// middle when it is not.
class EditorStrip extends StatelessWidget {
  /// Shows [children].
  const EditorStrip({required this.children, super.key});

  /// What is in it.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    ),
  );
}
