import 'package:flutter/material.dart';
import 'package:mpx_editor/src/surface/editor_ripple.dart';

/// What a pressed button is made of, for an [EditorPressBuilder].
@immutable
final class EditorPressFeedback {
  /// Creates the parts of a button.
  const EditorPressFeedback({
    required this.onPressed,
    required this.onHeld,
    required this.radius,
    required this.corners,
    required this.splash,
    required this.tokens,
    required this.child,
  });

  /// Called for a tap; null when it cannot be tapped.
  final VoidCallback? onPressed;

  /// Called for a finger that rests on it.
  final VoidCallback? onHeld;

  /// How far the press shows around the middle; null when it shows on all of
  /// [child].
  final double? radius;

  /// The corners of a press that shows on all of [child].
  final double corners;

  /// What spreads from this press.
  final Color splash;

  /// The rest of the look.
  final EditorPressTokens tokens;

  /// What is seen.
  final Widget child;
}

/// Shows and takes the presses of a button: a host's own effect in place of
/// the editor's. What screen readers say is around it already.
typedef EditorPressBuilder =
    Widget Function(BuildContext context, EditorPressFeedback press);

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
    this.pressFill = const Color(0x00000000),
    this.splash = const Color(0x40FFFFFF),
    this.wordSplash = const Color(0x30FFFFFF),
    this.radius = 20,
    this.wordCorners = 6,
    this.ripple = const EditorRipple(
      grows: Duration(milliseconds: 225),
      fades: Duration(milliseconds: 150),
      curve: Cubic(0.4, 0, 0.2, 1),
    ),
    this.cursor = WidgetStateMouseCursor.adaptiveClickable,
    this.builder,
  });

  /// The look on iOS: a plate for as long as the press, and no ripple.
  static const EditorPressTokens $IOS = EditorPressTokens(
    pressFill: Color(0x1FFFFFFF),
    splash: Color(0x00000000),
    wordSplash: Color(0x00000000),
  );

  /// The look on a desktop: no plate under the pointer, the sign itself gets
  /// brighter, and a ripple grows from where it was pressed.
  static const EditorPressTokens $Desktop = EditorPressTokens(
    rest: 0.85,
    off: 0.15,
    hoverFill: Color(0x00000000),
    pressFill: Color(0x00000000),
    splash: Color(0x18000000),
    wordSplash: Color(0x18000000),
    radius: 24,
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

  /// What spreads from a press on a word.
  final Color wordSplash;

  /// How far a press shows around the middle of a sign.
  final double radius;

  /// The corners of a press on a word, which shows on all of it.
  final double wordCorners;

  /// How it spreads.
  final EditorRipple ripple;

  /// The pointer over it.
  final MouseCursor cursor;

  /// Shows a press in place of the editor's own effect; null for that.
  /// Everything that is tapped goes through it, the menus and sheets of the
  /// editor included.
  final EditorPressBuilder? builder;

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
    Color? wordSplash,
    double? radius,
    double? wordCorners,
    EditorRipple? ripple,
    MouseCursor? cursor,
    EditorPressBuilder? Function()? builder,
  }) => EditorPressTokens(
    rest: rest ?? this.rest,
    hovered: hovered ?? this.hovered,
    off: off ?? this.off,
    hoverFill: hoverFill ?? this.hoverFill,
    pressFill: pressFill ?? this.pressFill,
    splash: splash ?? this.splash,
    wordSplash: wordSplash ?? this.wordSplash,
    radius: radius ?? this.radius,
    wordCorners: wordCorners ?? this.wordCorners,
    ripple: ripple ?? this.ripple,
    cursor: cursor ?? this.cursor,
    builder: builder == null ? this.builder : builder(),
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
      other.wordSplash == wordSplash &&
      other.radius == radius &&
      other.wordCorners == wordCorners &&
      other.ripple == ripple &&
      other.cursor == cursor &&
      other.builder == builder;

  @override
  int get hashCode => Object.hash(
    rest,
    hovered,
    off,
    hoverFill,
    pressFill,
    splash,
    wordSplash,
    radius,
    wordCorners,
    ripple,
    cursor,
    builder,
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
