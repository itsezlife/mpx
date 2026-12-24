import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/files/file_badge.dart';

/// The measures and type of a file row, in logical pixels: where its badge,
/// texts and check stand, how it shows a press. Colours are
/// [FileRowTokens]'.
///
/// A host's own surface (a confirmation's list of files) draws the same row
/// with a style of its own, started from a preset with [copyWith].
@immutable
final class FileRowStyle {
  /// Creates a style.
  const FileRowStyle({
    required this.height,
    required this.badgeExtent,
    required this.badgeStart,
    required this.badgeTop,
    required this.badgeRadius,
    required this.extensionStyle,
    required this.textStart,
    required this.textTop,
    required this.textGap,
    required this.endInset,
    required this.nameStyle,
    required this.subtitleStyle,
    required this.checkExtent,
    required this.checkFrame,
    required this.checkStart,
    required this.checkTop,
    this.checkDuration = const Duration(milliseconds: 200),
    this.pressFade = const Duration(milliseconds: 200),
    this.disabledOpacity = 0.3,
  }) : assert(checkFrame >= checkExtent, 'The ring lies around the check.');

  /// Android's values.
  static const FileRowStyle $Android = FileRowStyle(
    height: 64,
    badgeExtent: 42,
    badgeStart: 15,
    badgeTop: 12,
    badgeRadius: 4,
    extensionStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
    textStart: 72,
    textTop: 9,
    textGap: 4,
    endInset: 8,
    nameStyle: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.bold,
      height: 21 / 16,
    ),
    subtitleStyle: TextStyle(fontSize: 13, height: 17 / 13),
    checkExtent: 21,
    checkFrame: 24,
    checkStart: 38,
    checkTop: 36,
  );

  /// iOS's values.
  static const FileRowStyle $IOS = FileRowStyle(
    height: 59,
    badgeExtent: 40,
    badgeStart: 12,
    badgeTop: 10,
    badgeRadius: 12,
    extensionStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
    textStart: 65,
    textTop: 11,
    textGap: 1,
    endInset: 24,
    nameStyle: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      height: 19 / 16,
    ),
    subtitleStyle: TextStyle(fontSize: 14, height: 16 / 14),
    checkExtent: 21,
    checkFrame: 24,
    checkStart: 34,
    checkTop: 32,
  );

  /// The row's height; more when a larger text scale needs it.
  final double height;

  /// The badge's side.
  final double badgeExtent;

  /// The badge's distance from the row's leading edge.
  final double badgeStart;

  /// The badge's distance from the row's top.
  final double badgeTop;

  /// The corners of the badge's tile and thumbnail.
  final double badgeRadius;

  /// The extension's type on the tile.
  final TextStyle extensionStyle;

  /// Where the name and the subtitle start.
  final double textStart;

  /// The space above the name.
  final double textTop;

  /// The space between the name and the subtitle, and at least as much below
  /// it, in a row a larger text scale grows.
  final double textGap;

  /// The space after the texts, and after a trailing slot.
  final double endInset;

  /// The name's type. It sets its line height, so the row does not take the
  /// host's and the lines stand where the style puts them.
  final TextStyle nameStyle;

  /// The subtitle's type, with its line height as [nameStyle].
  final TextStyle subtitleStyle;

  /// The check's diameter.
  final double checkExtent;

  /// The check with the ring that sets it off from the badge.
  final double checkFrame;

  /// The check frame's distance from the row's leading edge.
  final double checkStart;

  /// The check frame's distance from the row's top.
  final double checkTop;

  /// How long the check takes to grow in or shrink away.
  final Duration checkDuration;

  /// How long the press highlight takes to fade once the finger is up; it
  /// shows at once.
  final Duration pressFade;

  /// The opacity of a disabled row.
  final double disabledOpacity;

  /// This style with the given values changed.
  FileRowStyle copyWith({
    double? height,
    double? badgeExtent,
    double? badgeStart,
    double? badgeTop,
    double? badgeRadius,
    TextStyle? extensionStyle,
    double? textStart,
    double? textTop,
    double? textGap,
    double? endInset,
    TextStyle? nameStyle,
    TextStyle? subtitleStyle,
    double? checkExtent,
    double? checkFrame,
    double? checkStart,
    double? checkTop,
    Duration? checkDuration,
    Duration? pressFade,
    double? disabledOpacity,
  }) => FileRowStyle(
    height: height ?? this.height,
    badgeExtent: badgeExtent ?? this.badgeExtent,
    badgeStart: badgeStart ?? this.badgeStart,
    badgeTop: badgeTop ?? this.badgeTop,
    badgeRadius: badgeRadius ?? this.badgeRadius,
    extensionStyle: extensionStyle ?? this.extensionStyle,
    textStart: textStart ?? this.textStart,
    textTop: textTop ?? this.textTop,
    textGap: textGap ?? this.textGap,
    endInset: endInset ?? this.endInset,
    nameStyle: nameStyle ?? this.nameStyle,
    subtitleStyle: subtitleStyle ?? this.subtitleStyle,
    checkExtent: checkExtent ?? this.checkExtent,
    checkFrame: checkFrame ?? this.checkFrame,
    checkStart: checkStart ?? this.checkStart,
    checkTop: checkTop ?? this.checkTop,
    checkDuration: checkDuration ?? this.checkDuration,
    pressFade: pressFade ?? this.pressFade,
    disabledOpacity: disabledOpacity ?? this.disabledOpacity,
  );
}

/// The colours of a file row and its badge, from the host.
@immutable
final class FileRowTokens {
  /// Creates tokens.
  const FileRowTokens({
    this.name = const Color(0xFFFFFFFF),
    this.subtitle = const Color(0xFF9E9E9E),
    this.badgeBlue = const Color(0xFF519FE0),
    this.badgeGreen = const Color(0xFF5FB860),
    this.badgeRed = const Color(0xFFE56A5E),
    this.badgeYellow = const Color(0xFFE9AB3F),
    this.badgeForeground = const Color(0xFFFFFFFF),
    this.checkFill = const Color(0xFF3390EC),
    this.checkMark = const Color(0xFFFFFFFF),
    this.checkRing = const Color(0xFF000000),
    this.pressed = const Color(0x1AFFFFFF),
  });

  /// The name.
  final Color name;

  /// The subtitle.
  final Color subtitle;

  /// The tile of [FileBadgeFamily.blue].
  final Color badgeBlue;

  /// The tile of [FileBadgeFamily.green].
  final Color badgeGreen;

  /// The tile of [FileBadgeFamily.red].
  final Color badgeRed;

  /// The tile of [FileBadgeFamily.yellow].
  final Color badgeYellow;

  /// The extension on a tile.
  final Color badgeForeground;

  /// The check.
  final Color checkFill;

  /// The tick in the check.
  final Color checkMark;

  /// The ring around the check: the colour behind the row, so the check
  /// reads as cut out of the badge.
  final Color checkRing;

  /// Over the row while it is pressed.
  final Color pressed;

  /// The tile of [family].
  Color badgeOf(FileBadgeFamily family) => switch (family) {
    FileBadgeFamily.blue => badgeBlue,
    FileBadgeFamily.green => badgeGreen,
    FileBadgeFamily.red => badgeRed,
    FileBadgeFamily.yellow => badgeYellow,
  };
}
