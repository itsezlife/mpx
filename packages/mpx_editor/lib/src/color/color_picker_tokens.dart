import 'package:flutter/material.dart';

/// The sizes, the motion and the signs of a `ColorPickerSheet`.
@immutable
final class ColorPickerTokens {
  /// Creates tokens; the defaults are the preset look.
  const ColorPickerTokens({
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 12),
    this.corners = 10,
    this.markWidth = 3,
    this.knob = 13,
    this.knobRing = 3,
    this.knobRingColor = const Color(0xFFFFFFFF),
    this.knobShadow = const Color(0xFF000000),
    this.knobElevation = 2,
    this.track = 12,
    this.trackReach = 40,
    this.tabChanges = const Duration(milliseconds: 200),
    this.tabCurve = Curves.easeOutCubic,
    this.entryCorners = 8,
    this.buttonCorners = 8,
    this.buttonPadding = const EdgeInsets.symmetric(
      horizontal: 14,
      vertical: 10,
    ),
    this.buttonGap = 8,
    this.eyedropper = Icons.colorize_rounded,
    this.done = Icons.check_rounded,
  });

  /// Around all of it.
  final EdgeInsets padding;

  /// The radius of the corners of the table and the map.
  final double corners;

  /// How thick the frame of the chosen cell is.
  final double markWidth;

  /// The radius of the disc on the map and on a slider.
  final double knob;

  /// How thick the ring around its colour is.
  final double knobRing;

  /// The ring.
  final Color knobRingColor;

  /// Under the ring.
  final Color knobShadow;

  /// How far the shadow goes.
  final double knobElevation;

  /// How high a slider is.
  final double track;

  /// How high the place is where a slider takes a finger.
  final double trackReach;

  /// How long the plate of a tab takes to the next.
  final Duration tabChanges;

  /// How it goes there.
  final Curve tabCurve;

  /// The radius of the corners of a number.
  final double entryCorners;

  /// The radius of the corners of a word that is a button.
  final double buttonCorners;

  /// Around such a word.
  final EdgeInsets buttonPadding;

  /// Between two of them.
  final double buttonGap;

  /// The sign that goes to the picture.
  final IconData eyedropper;

  /// The sign that is done.
  final IconData done;

  /// These tokens with the given fields replaced.
  ColorPickerTokens copyWith({
    EdgeInsets? padding,
    double? corners,
    double? markWidth,
    double? knob,
    double? knobRing,
    Color? knobRingColor,
    Color? knobShadow,
    double? knobElevation,
    double? track,
    double? trackReach,
    Duration? tabChanges,
    Curve? tabCurve,
    double? entryCorners,
    double? buttonCorners,
    EdgeInsets? buttonPadding,
    double? buttonGap,
    IconData? eyedropper,
    IconData? done,
  }) => ColorPickerTokens(
    padding: padding ?? this.padding,
    corners: corners ?? this.corners,
    markWidth: markWidth ?? this.markWidth,
    knob: knob ?? this.knob,
    knobRing: knobRing ?? this.knobRing,
    knobRingColor: knobRingColor ?? this.knobRingColor,
    knobShadow: knobShadow ?? this.knobShadow,
    knobElevation: knobElevation ?? this.knobElevation,
    track: track ?? this.track,
    trackReach: trackReach ?? this.trackReach,
    tabChanges: tabChanges ?? this.tabChanges,
    tabCurve: tabCurve ?? this.tabCurve,
    entryCorners: entryCorners ?? this.entryCorners,
    buttonCorners: buttonCorners ?? this.buttonCorners,
    buttonPadding: buttonPadding ?? this.buttonPadding,
    buttonGap: buttonGap ?? this.buttonGap,
    eyedropper: eyedropper ?? this.eyedropper,
    done: done ?? this.done,
  );

  @override
  bool operator ==(Object other) =>
      other is ColorPickerTokens &&
      other.padding == padding &&
      other.corners == corners &&
      other.markWidth == markWidth &&
      other.knob == knob &&
      other.knobRing == knobRing &&
      other.knobRingColor == knobRingColor &&
      other.knobShadow == knobShadow &&
      other.knobElevation == knobElevation &&
      other.track == track &&
      other.trackReach == trackReach &&
      other.tabChanges == tabChanges &&
      other.tabCurve == tabCurve &&
      other.entryCorners == entryCorners &&
      other.buttonCorners == buttonCorners &&
      other.buttonPadding == buttonPadding &&
      other.buttonGap == buttonGap &&
      other.eyedropper == eyedropper &&
      other.done == done;

  @override
  int get hashCode => Object.hash(
    padding,
    corners,
    markWidth,
    knob,
    knobRing,
    knobRingColor,
    knobShadow,
    knobElevation,
    track,
    trackReach,
    tabChanges,
    tabCurve,
    entryCorners,
    buttonCorners,
    buttonPadding,
    buttonGap,
    eyedropper,
    done,
  );
}
