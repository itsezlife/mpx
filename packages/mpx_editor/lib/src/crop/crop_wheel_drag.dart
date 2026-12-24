import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/crop/crop_policy.dart';

/// One drag of the angle wheel: from pixels and time to an angle.
///
/// Internal to the engine.
@internal
final class CropWheelDrag {
  /// Starts a drag of a wheel that stands at [start] degrees.
  CropWheelDrag(this._rules, double start)
    : _raw = start,
      // A crop opened with a larger angle keeps it until the user turns back.
      _range = start.abs() > _rules.range ? start.abs() : _rules.range,
      // A drag that starts near 0 is on its way out of the zone: only
      // entering it holds.
      _inZone = _isInZone(_rules, start),
      _clock = _holdLength(_rules);

  final CropWheel _rules;
  final double _range;
  double _raw;

  bool _inZone;
  Duration _clock;
  double _pull = 0;

  /// The angle to show, in degrees.
  double get degrees {
    final value = _raw * (1 - Curves.easeInOut.transform(_pull));
    return value.abs() < _rules.deadZone ? 0 : value;
  }

  /// Whether [degrees] is an end of the range.
  bool get isAtEnd => degrees.abs() == _range;

  /// Whether time alone changes [degrees].
  bool get needsFrames =>
      _pull > 0 || (_inZone && _clock < _holdLength(_rules));

  /// The finger moved by [delta] logical pixels: to the left turns clockwise.
  void moveBy(double delta) {
    _raw = (_raw - delta * _rules.degreesPerPixel)
        .clamp(-_range, _range)
        .toDouble();
    final inZone = _isInZone(_rules, _raw);
    if (inZone && !_inZone) _clock = Duration.zero;
    _inZone = inZone;
  }

  /// Lets [elapsed] pass.
  void advance(Duration elapsed) {
    final hold = _rules.hold;
    if (hold == null) return;
    _clock += elapsed;
    final pulls =
        _inZone &&
        _clock >= hold.delay &&
        _clock < hold.delay + hold.ease + hold.rest;
    final share = hold.ease == Duration.zero
        ? 1.0
        : elapsed.inMicroseconds / hold.ease.inMicroseconds;
    _pull = (_pull + (pulls ? share : -share)).clamp(0, 1).toDouble();
  }

  static bool _isInZone(CropWheel rules, double degrees) =>
      degrees.abs() < (rules.hold?.zone ?? 0);

  static Duration _holdLength(CropWheel rules) => switch (rules.hold) {
    null => Duration.zero,
    final hold => hold.delay + hold.ease + hold.rest + hold.ease,
  };
}
