import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:mpx_editor/src/color/color_picker_tokens.dart';
import 'package:mpx_editor/src/surface/editor_sheet.dart';

/// The look of the colour tools. Styles merge over the surface's text root.
@immutable
final class ColorTokens {
  /// Creates tokens; the defaults are the preset look.
  const ColorTokens({
    this.sheet = const EditorSheetTokens(),
    this.picker = const ColorPickerTokens(),
    this.foreground = const Color(0xFFFFFFFF),
    this.dimmed = const Color(0x99FFFFFF),
    this.field = const Color(0xFF303030),
    this.tabs = const Color(0xFF303030),
    this.tab = const Color(0xFF5B5B5B),
    this.label = const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
    this.number = const TextStyle(fontSize: 15),
    this.button = const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    this.checkerLight = const Color(0xFFFFFFFF),
    this.checkerDark = const Color(0xFFCCCCCC),
    this.selectorOnDark = const Color(0xFFFFFFFF),
    this.selectorOnLight = const Color(0xFF000000),
    this.brightFrom = 0.721,
    this.swatchOutline = const Color(0x33FFFFFF),
    this.swatch = 44,
    this.swatchMargin = 4,
    this.ring = 2,
    this.ringGap = 3,
    this.changes = const Duration(milliseconds: 150),
  });

  /// The look in a window: the picker is a box.
  static const ColorTokens $Desktop = ColorTokens(
    sheet: EditorSheetTokens.$Desktop,
    swatch: 26,
    swatchMargin: 3,
    ringGap: 2,
    changes: Duration(milliseconds: 140),
  );

  /// The picker's sheet.
  final EditorSheetTokens sheet;

  /// The sizes and the signs in it.
  final ColorPickerTokens picker;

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

  /// The words that keep a colour and give it back.
  final TextStyle button;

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

  /// The side of a colour's place in the line, less where there is no room.
  final double swatch;

  /// Around a colour in its place.
  final double swatchMargin;

  /// How thick the ring around the chosen one is.
  final double ring;

  /// Between that and the colour.
  final double ringGap;

  /// How long the ring takes to come and to go.
  final Duration changes;

  /// These tokens with the given fields replaced.
  ColorTokens copyWith({
    EditorSheetTokens? sheet,
    ColorPickerTokens? picker,
    Color? foreground,
    Color? dimmed,
    Color? field,
    Color? tabs,
    Color? tab,
    TextStyle? label,
    TextStyle? number,
    TextStyle? button,
    Color? checkerLight,
    Color? checkerDark,
    Color? selectorOnDark,
    Color? selectorOnLight,
    double? brightFrom,
    Color? swatchOutline,
    double? swatch,
    double? swatchMargin,
    double? ring,
    double? ringGap,
    Duration? changes,
  }) => ColorTokens(
    sheet: sheet ?? this.sheet,
    picker: picker ?? this.picker,
    foreground: foreground ?? this.foreground,
    dimmed: dimmed ?? this.dimmed,
    field: field ?? this.field,
    tabs: tabs ?? this.tabs,
    tab: tab ?? this.tab,
    label: label ?? this.label,
    number: number ?? this.number,
    button: button ?? this.button,
    checkerLight: checkerLight ?? this.checkerLight,
    checkerDark: checkerDark ?? this.checkerDark,
    selectorOnDark: selectorOnDark ?? this.selectorOnDark,
    selectorOnLight: selectorOnLight ?? this.selectorOnLight,
    brightFrom: brightFrom ?? this.brightFrom,
    swatchOutline: swatchOutline ?? this.swatchOutline,
    swatch: swatch ?? this.swatch,
    swatchMargin: swatchMargin ?? this.swatchMargin,
    ring: ring ?? this.ring,
    ringGap: ringGap ?? this.ringGap,
    changes: changes ?? this.changes,
  );

  @override
  bool operator ==(Object other) =>
      other is ColorTokens &&
      other.sheet == sheet &&
      other.picker == picker &&
      other.foreground == foreground &&
      other.dimmed == dimmed &&
      other.field == field &&
      other.tabs == tabs &&
      other.tab == tab &&
      other.label == label &&
      other.number == number &&
      other.button == button &&
      other.checkerLight == checkerLight &&
      other.checkerDark == checkerDark &&
      other.selectorOnDark == selectorOnDark &&
      other.selectorOnLight == selectorOnLight &&
      other.brightFrom == brightFrom &&
      other.swatchOutline == swatchOutline &&
      other.swatch == swatch &&
      other.swatchMargin == swatchMargin &&
      other.ring == ring &&
      other.ringGap == ringGap &&
      other.changes == changes;

  @override
  int get hashCode => Object.hashAll([
    sheet,
    picker,
    foreground,
    dimmed,
    field,
    tabs,
    tab,
    label,
    number,
    button,
    checkerLight,
    checkerDark,
    selectorOnDark,
    selectorOnLight,
    brightFrom,
    swatchOutline,
    swatch,
    swatchMargin,
    ring,
    ringGap,
    changes,
  ]);
}
