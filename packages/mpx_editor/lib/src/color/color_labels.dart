import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// The words of the colour tools, shown and read by screen readers; the host's
/// own in its language.
@immutable
final class ColorLabels {
  /// Creates labels; the defaults are English.
  const ColorLabels({
    this.grid = 'Grid',
    this.spectrum = 'Spectrum',
    this.sliders = 'Sliders',
    this.red = 'Red',
    this.green = 'Green',
    this.blue = 'Blue',
    this.opacity = 'Opacity',
    this.hex = 'Hex colour #',
    this.eyedropper = 'Take a colour from the picture',
    this.done = 'Done',
    this.cancel = 'Cancel',
    this.close = 'Close',
    this.color = 'Colour',
  });

  /// The tab with the table.
  final String grid;

  /// The tab with the map.
  final String spectrum;

  /// The tab with the sliders.
  final String sliders;

  /// The first slider.
  final String red;

  /// The second slider.
  final String green;

  /// The third slider.
  final String blue;

  /// The slider under every tab.
  final String opacity;

  /// Before the field with the digits.
  final String hex;

  /// The button that goes to the picture.
  final String eyedropper;

  /// The button that closes the picker.
  final String done;

  /// The button that gives back the colour there was, where there is one.
  final String cancel;

  /// The way out behind the picker.
  final String close;

  /// Before a colour's digits, for screen readers.
  final String color;

  /// What screen readers say for [color].
  String nameOf(EditColor color) =>
      '${this.color} #'
      '${color.argb.toRadixString(16).padLeft(8, '0').substring(2)}';

  /// These words with the given fields replaced.
  ColorLabels copyWith({
    String? grid,
    String? spectrum,
    String? sliders,
    String? red,
    String? green,
    String? blue,
    String? opacity,
    String? hex,
    String? eyedropper,
    String? done,
    String? cancel,
    String? close,
    String? color,
  }) => ColorLabels(
    grid: grid ?? this.grid,
    spectrum: spectrum ?? this.spectrum,
    sliders: sliders ?? this.sliders,
    red: red ?? this.red,
    green: green ?? this.green,
    blue: blue ?? this.blue,
    opacity: opacity ?? this.opacity,
    hex: hex ?? this.hex,
    eyedropper: eyedropper ?? this.eyedropper,
    done: done ?? this.done,
    cancel: cancel ?? this.cancel,
    close: close ?? this.close,
    color: color ?? this.color,
  );
}
