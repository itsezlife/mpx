import 'package:flutter/animation.dart';

/// One quantity of a gesture (a coordinate or an angle) that places may catch:
/// where the finger asks it to be, and where it is.
///
/// [G] names a place; its position may move while it holds. The rules are
/// `EntitySnapping`'s, already in this quantity's unit.
final class EntitySnapTrack<G extends Object> {
  /// Creates the track at [value]. A place of [places] it already stands on
  /// holds it when [startsHeld], else is passed over until it is left.
  EntitySnapTrack(
    double value,
    Map<G, double> places, {
    required this.reach,
    required this.release,
    required this.maxSpeed,
    required this.dwell,
    required this.ease,
    required this.rest,
    required bool startsHeld,
  }) : _wanted = value {
    final here = _nearest(places, startsHeld ? _onIt : reach);
    if (here == null) return;
    if (startsHeld) {
      _held = here;
      _place = places[here]!;
    } else {
      _passed = here;
    }
  }

  // Rounding in the recipe leaves a caught entity this far off at most.
  static const double _onIt = 0.05;

  /// How near a place catches.
  final double reach;

  /// How far away it lets go.
  final double release;

  /// The fastest the quantity may change to be caught, in units a second.
  final double maxSpeed;

  /// How long it stays within reach first.
  final Duration dwell;

  /// How long the way to a place, and back, takes.
  final Duration ease;

  /// How long after a catch no other follows.
  final Duration rest;

  double _wanted;
  G? _held;
  double _place = 0;
  G? _waiting;
  Duration _wait = Duration.zero;
  G? _passed;
  Duration _resting = Duration.zero;

  // The way that is left, and for how long.
  double _lag = 0;
  Duration _easing = Duration.zero;

  /// The place that holds it.
  G? get held => _held;

  /// Whether that place caught it; false for one it stood on from the start.
  bool get isCaught => _held != null && _caught;
  bool _caught = false;

  /// Where it comes to rest.
  double get end => _held == null ? _wanted : _place;

  /// Where it is now.
  double get value => isEasing
      ? end +
            _lag *
                (1 -
                    Curves.ease.transform(
                      1 - _easing.inMicroseconds / ease.inMicroseconds,
                    ))
      : end;

  /// Whether it is on its way by itself.
  bool get isEasing => _easing > Duration.zero;

  /// The finger asks for [wanted], changing by [speed] units a second, with
  /// [places] about (none lets it go); returns whether one caught it now.
  bool moveTo(double wanted, Map<G, double> places, {double speed = 0}) {
    final before = value;
    _wanted = wanted;
    final isSlow = speed.abs() <= maxSpeed;
    final held = _held;
    if (held != null) {
      final place = places[held];
      if (place != null && isSlow && (wanted - place).abs() <= release) {
        _place = place;
        return false;
      }
      _passed = place == null ? null : held;
      _go(before, null);
    }
    if (_passed case final passed?) {
      final place = places[passed];
      if (place == null || (wanted - place).abs() > release) _passed = null;
    }
    final near = isSlow && _resting <= Duration.zero
        ? _nearest(places, reach)
        : null;
    if (near == null || near == _passed) {
      _waiting = null;
      return false;
    }
    _place = places[near]!;
    if (near != _waiting) {
      _waiting = near;
      _wait = dwell;
    }
    return _wait <= Duration.zero && _catch();
  }

  /// Lets [elapsed] pass; returns whether a place caught it.
  bool advance(Duration elapsed) {
    _resting -= elapsed;
    _easing -= elapsed;
    if (_waiting == null) return false;
    _wait -= elapsed;
    return _wait <= Duration.zero && _catch();
  }

  /// The finger is gone: what it waited for does not come.
  void letGo() => _waiting = null;

  bool _catch() {
    final before = value;
    _go(before, _waiting);
    _waiting = null;
    _resting = rest;
    _caught = true;
    return true;
  }

  void _go(double from, G? held) {
    _held = held;
    _lag = from - end;
    _easing = ease;
  }

  G? _nearest(Map<G, double> places, double within) {
    G? result;
    var nearest = within;
    for (final MapEntry(:key, :value) in places.entries) {
      final distance = (value - _wanted).abs();
      if (distance > nearest) continue;
      nearest = distance;
      result = key;
    }
    return result;
  }
}
