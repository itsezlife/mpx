import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:mpx_editor/src/surface/editor_sheet.dart';

/// The look of the colour tools. Styles merge over the surface's text root.
@immutable
final class ColorTokens {
  /// Creates tokens; the defaults are the preset look.
  const ColorTokens({
    this.sheet = const EditorSheetTokens(),
    this.foreground = const Color(0xFFFFFFFF),
    this.dimmed = const Color(0x99FFFFFF),
    this.field = const Color(0xFF303030),
    this.tabs = const Color(0xFF303030),
    this.tab = const Color(0xFF5B5B5B),
    this.label = const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
    this.number = const TextStyle(fontSize: 15),
    this.checkerLight = const Color(0xFFFFFFFF),
    this.checkerDark = const Color(0xFFCCCCCC),
    this.selectorOnDark = const Color(0xFFFFFFFF),
    this.selectorOnLight = const Color(0xFF000000),
    this.brightFrom = 0.721,
    this.swatchOutline = const Color(0x33FFFFFF),
  });

  /// The picker's sheet.
  final EditorSheetTokens sheet;

  /// Words and glyphs.
  final Color foreground;

  /// The names of the sliders.
  final Color dimmed;

  /// Behind a number or the digits.
  final Color field;

  /// Behind the tabs.
  final Color tabs;

  /// Behind the tab that shows.
  final Color tab;

  /// The names of the tabs and the sliders.
  final TextStyle label;

  /// The numbers and the digits.
  final TextStyle number;

  /// The light squares under a colour that is seen through.
  final Color checkerLight;

  /// The dark ones.
  final Color checkerDark;

  /// The mark of the chosen colour on a dark one.
  final Color selectorOnDark;

  /// And on a bright one.
  final Color selectorOnLight;

  /// How bright a colour is from where the mark on it is dark.
  final double brightFrom;

  /// Around a colour in the line, so that one like the background is seen.
  final Color swatchOutline;
}
