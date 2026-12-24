import 'package:flutter/material.dart';
import 'package:mpx_editor/src/surface/editor_ripple.dart';

/// What everything that is tapped looks like at rest, under a pointer, pressed
/// and turned off.
@immutable
final class EditorPressTokens {
  /// Creates tokens; the defaults are the preset look.
  const EditorPressTokens({
    this.rest = 1,
    this.hovered = 1,
    this.off = 0.4,
    this.hoverFill = const Color(0x14FFFFFF),
    this.pressFill = const Color(0x1FFFFFFF),
    this.splash = const Color(0x1FFFFFFF),
    this.ripple,
    this.cursor = WidgetStateMouseCursor.adaptiveClickable,
  });

  /// The look on a desktop: no plate under the pointer, the sign itself gets
  /// brighter, and a ripple grows from where it was pressed.
  static const EditorPressTokens $Desktop = EditorPressTokens(
    rest: 0.85,
    off: 0.15,
    hoverFill: Color(0x00000000),
    pressFill: Color(0x00000000),
    splash: Color(0x18000000),
    ripple: EditorRipple(),
    cursor: WidgetStateMouseCursor.clickable,
  );

  /// How much is seen of a sign, as a share of its colour. One that is on
  /// keeps its colour, under a pointer too.
  final double rest;

  /// How much of it under a pointer.
  final double hovered;

  /// How much is seen of a sign or a word that can do nothing now.
  final double off;

  /// The plate under a pointer.
  final Color hoverFill;

  /// The plate of a press.
  final Color pressFill;

  /// What spreads from a press.
  final Color splash;

  /// How it spreads; null for the way of the theme.
  final EditorRipple? ripple;

  /// The pointer over it.
  final MouseCursor cursor;

  /// [color] as a sign has it that is on or not, can do something or not, and
  /// has the pointer over it or not.
  Color signOf(
    Color color, {
    bool isOn = false,
    bool isEnabled = true,
    bool isHovered = false,
  }) {
    final share = switch ((isEnabled, isOn, isHovered)) {
      (false, _, _) => off,
      (true, true, _) => 1.0,
      (true, false, true) => hovered,
      (true, false, false) => rest,
    };
    return share == 1 ? color : color.withValues(alpha: color.a * share);
  }

  /// These tokens with the given fields replaced.
  EditorPressTokens copyWith({
    double? rest,
    double? hovered,
    double? off,
    Color? hoverFill,
    Color? pressFill,
    Color? splash,
    EditorRipple? Function()? ripple,
    MouseCursor? cursor,
  }) => EditorPressTokens(
    rest: rest ?? this.rest,
    hovered: hovered ?? this.hovered,
    off: off ?? this.off,
    hoverFill: hoverFill ?? this.hoverFill,
    pressFill: pressFill ?? this.pressFill,
    splash: splash ?? this.splash,
    ripple: ripple == null ? this.ripple : ripple(),
    cursor: cursor ?? this.cursor,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorPressTokens &&
      other.rest == rest &&
      other.hovered == hovered &&
      other.off == off &&
      other.hoverFill == hoverFill &&
      other.pressFill == pressFill &&
      other.splash == splash &&
      other.ripple == ripple &&
      other.cursor == cursor;

  @override
  int get hashCode => Object.hash(
    rest,
    hovered,
    off,
    hoverFill,
    pressFill,
    splash,
    ripple,
    cursor,
  );
}

/// Gives every `EditorPress` below its look. The edit surface puts one up with
/// the skin's.
class EditorPressScope extends InheritedWidget {
  /// Gives [tokens] to [child].
  const EditorPressScope({
    required this.tokens,
    required super.child,
    super.key,
  });

  /// The look.
  final EditorPressTokens tokens;

  /// The look at [context]; the preset one without a scope.
  static EditorPressTokens of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EditorPressScope>()?.tokens ??
      const EditorPressTokens();

  @override
  bool updateShouldNotify(EditorPressScope oldWidget) =>
      oldWidget.tokens != tokens;
}
