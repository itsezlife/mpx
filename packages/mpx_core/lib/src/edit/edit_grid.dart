import 'package:meta/meta.dart';

/// The grids every number of an edit recipe is rounded to, and the integers
/// those grids are stored as.
///
/// Parts are compared for "has changes" and their encoded form keys caches,
/// so a number that took another arithmetic path to the same place (dragged
/// there and back, decoded from storage) must be the same number. Rounding
/// once, where a value is created, gives that; comparing with an epsilon
/// would not, because it has no matching hash.
///
/// | Quantity | Grid | Why |
/// | --- | --- | --- |
/// | Length, in source pixels | 1/64 | exact in binary; far below a visible shift |
/// | Angle, in degrees | 1/4096 | exact in binary; under 1/50 of a pixel across a 4000 px picture |
/// | Fraction or scale | 1/100000 | decimal, so 0.07 stays 0.07 |
/// | Stroke width factor | 1/256 | exact in binary, and short in storage |
///
/// Internal to the package: parts round with it, the codec stores its units.
@internal
abstract final class EditGrid {
  static const int _length = 64;
  static const int _angle = 4096;
  static const int _fraction = 100000;
  static const int _width = 256;

  static const int _turn = 360 * _angle;

  /// The lowest length above zero.
  static const double minLength = 1 / _length;

  /// The lowest fraction or scale above zero.
  static const double minFraction = 1 / _fraction;

  // --- Rounding --------------------------------------------------------------

  /// [value] on the length grid; [name] names it when it is not finite.
  static double length(double value, String name) =>
      lengthOf(lengthUnits(_finite(value, name)));

  /// [value] on the length grid, at least [min].
  static double lengthAtLeast(double min, double value, String name) {
    final rounded = length(value, name);
    return rounded < min ? min : rounded;
  }

  /// The highest length on the grid that is not above [value].
  static double lengthBelow(double value) =>
      lengthOf((value * _length).floor());

  /// [degrees] on the angle grid, in (-180, 180].
  static double angle(double degrees) {
    final units = angleUnits(_finite(degrees, 'degrees')) % _turn;
    return angleOf(units > _turn ~/ 2 ? units - _turn : units);
  }

  /// [value] on the fraction grid, inside [min] and [max].
  static double fraction(
    double value,
    String name, {
    double min = 0,
    double max = 1,
  }) => fractionOf(
    fractionUnits(_finite(value, name).clamp(min, max).toDouble()),
  );

  /// [value], a stroke's width factor, on its grid and not below zero.
  static double width(double value, String name) {
    final units = widthUnits(_finite(value, name));
    return widthOf(units < 0 ? 0 : units);
  }

  // --- Storage units ---------------------------------------------------------

  /// [length] in grid steps.
  static int lengthUnits(double length) => (length * _length).round();

  /// The length of [units] grid steps.
  static double lengthOf(int units) => units / _length;

  /// [degrees] in grid steps.
  static int angleUnits(double degrees) => (degrees * _angle).round();

  /// The degrees of [units] grid steps.
  static double angleOf(int units) => units / _angle;

  /// [fraction] in grid steps.
  static int fractionUnits(double fraction) => (fraction * _fraction).round();

  /// The fraction of [units] grid steps.
  static double fractionOf(int units) => units / _fraction;

  /// [width] in grid steps.
  static int widthUnits(double width) => (width * _width).round();

  /// The width factor of [units] grid steps.
  static double widthOf(int units) => units / _width;

  static double _finite(double value, String name) => value.isFinite
      ? value
      : throw ArgumentError.value(value, name, 'Must be finite');
}
