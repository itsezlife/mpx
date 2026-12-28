import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/color/color_space.dart';

/// The three ways of the picker.
enum ColorPickerTab {
  /// A table of colours.
  grid,

  /// A map of all hues.
  spectrum,

  /// A slider for each of red, green and blue, and the colour's hex digits.
  sliders,
}

/// A part of a colour that has a slider.
enum ColorChannel {
  /// Red.
  red(16),

  /// Green.
  green(8),

  /// Blue.
  blue(0);

  const ColorChannel(this._shift);

  final int _shift;

  /// This part of [color], 0 to 255.
  int of(EditColor color) => color.argb >> _shift & 0xFF;

  /// [color] with this part set to [value], 0 to 255.
  EditColor set(EditColor color, int value) =>
      EditColor(color.argb & ~(0xFF << _shift) | value.clamp(0, 255) << _shift);
}

/// Picking any colour, without a widget. Every way of the picker works on one
/// colour, and all of them keep its opacity but the slider that sets it.
final class ColorPickerController implements ValueListenable<ColorPickerState> {
  /// Starts at [color], in [tab].
  ColorPickerController(
    EditColor color, {
    ColorPickerTab tab = ColorPickerTab.grid,
  }) : _state = ValueNotifier(ColorPickerState(color: color, tab: tab));

  final ValueNotifier<ColorPickerState> _state;

  @override
  ColorPickerState get value => _state.value;

  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _state.removeListener(listener);

  /// Releases the controller.
  void dispose() => _state.dispose();

  /// Shows another way to pick.
  void setTab(ColorPickerTab tab) =>
      _state.value = ColorPickerState(color: value.color, tab: tab);

  /// Takes the colour of the table at [place], 0 to 1 across and down.
  void pickGrid(Offset place) {
    if (!place.isFinite) return;
    _pick(
      ColorGrid.colorAt(
        (place.dy * ColorGrid.rows).floor().clamp(0, ColorGrid.rows - 1),
        (place.dx * ColorGrid.columns).floor().clamp(0, ColorGrid.columns - 1),
      ),
    );
  }

  /// Takes the colour of the map at [place], 0 to 1 across and down.
  void pickSpectrum(Offset place) {
    if (!place.isFinite) return;
    final held = Offset(place.dx.clamp(0, 1), place.dy.clamp(0, 1));
    _pick(ColorSpectrum.colorAt(held), spot: held);
  }

  /// Sets one [channel] to [level], 0 to 255.
  void setChannel(ColorChannel channel, int level) =>
      _pick(channel.set(value.color, level));

  /// Sets the opacity, 0 to 1.
  void setOpacity(double opacity) {
    if (!opacity.isFinite) return;
    final color = value.color.withAlpha((opacity.clamp(0, 1) * 255).round());
    _state.value = ColorPickerState(
      color: color,
      tab: value.tab,
      spot: value._spot,
    );
  }

  /// Takes the colour written as [digits]: three hex digits, six, or eight
  /// with the alpha first, with or without a `#`. Returns whether it is one.
  bool setHex(String digits) {
    final text = digits.trim().replaceFirst('#', '');
    if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(text)) return false;
    final full = switch (text.length) {
      3 => [for (final digit in text.split('')) '$digit$digit'].join(),
      6 || 8 => text,
      _ => null,
    };
    if (full == null) return false;
    final number = int.parse(full, radix: 16);
    if (full.length == 8) {
      _state.value = ColorPickerState(color: EditColor(number), tab: value.tab);
    } else {
      _pick(EditColor(number));
    }
    return true;
  }

  void _pick(EditColor color, {Offset? spot}) =>
      _state.value = ColorPickerState(
        color: color.withAlpha(value.color.alpha),
        tab: value.tab,
        spot: spot,
      );
}

/// What a [ColorPickerController] is at.
@immutable
final class ColorPickerState {
  /// Creates the state; [spot] is where on the map the colour was picked.
  const ColorPickerState({required this.color, required this.tab, Offset? spot})
    : _spot = spot;

  /// The colour.
  final EditColor color;

  /// The way that shows.
  final ColorPickerTab tab;

  final Offset? _spot;

  /// Where the colour is on the map: where the finger is, else the nearest.
  Offset get spot => _spot ?? ColorSpectrum.placeOf(color);

  /// The colour's six hex digits, and eight when it is seen through.
  String get hex =>
      color.alpha == 255 ? _digits(color).substring(2) : _digits(color);

  static String _digits(EditColor color) =>
      color.argb.toRadixString(16).padLeft(8, '0').toUpperCase();

  @override
  bool operator ==(Object other) =>
      other is ColorPickerState &&
      other.color == color &&
      other.tab == tab &&
      other._spot == _spot;

  @override
  int get hashCode => Object.hash(color, tab, _spot);
}
