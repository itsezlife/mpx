import 'package:mpx_cues/src/haptic/haptic_kind.dart';
import 'package:mpx_cues/src/haptic/haptic_pattern.dart';
import 'package:mpx_cues/src/haptic/haptic_player.dart';
import 'package:mpx_cues/src/haptic/web/web_vibrate_vm.dart'
    if (dart.library.js_interop) 'package:mpx_cues/src/haptic/web/web_vibrate_js.dart'
    as environment_specific;

/// The [HapticPlayer] of a page, over the browser's vibration.
///
/// A page only turns the motor on and off, so a strength is left out, and the
/// kinds, which are touches, are silent unless a host gives them lengths. The
/// browser lets nothing vibrate before the page was first touched, and does
/// not tell whether the device has a motor. A new haptic ends the one before.
final class WebHapticPlayer implements HapticPlayer {
  const WebHapticPlayer._(this._vibrate, this._lengthsOf, this._patternOf);

  /// The player of this page, or null where the browser cannot vibrate, as in
  /// Safari, and outside a browser.
  ///
  /// [lengthsOf] gives the vibration of each kind and [patternOf] that of a
  /// pattern: how long the motor is on, then still, and so on.
  static WebHapticPlayer? open({
    List<Duration> Function(HapticKind kind) lengthsOf = standardLengthsOf,
    List<Duration> Function(HapticPattern pattern) patternOf =
        standardPatternOf,
  }) => switch (environment_specific.$openWebVibrate()) {
    null => null,
    final vibrate => WebHapticPlayer._(vibrate, lengthsOf, patternOf),
  };

  final void Function(List<int> pattern) _vibrate;
  final List<Duration> Function(HapticKind kind) _lengthsOf;
  final List<Duration> Function(HapticPattern pattern) _patternOf;

  /// Nothing, for every kind.
  static List<Duration> standardLengthsOf(HapticKind kind) => const [];

  /// The steps of [pattern], those of different strengths as one.
  static List<Duration> standardPatternOf(HapticPattern pattern) {
    final lengths = [Duration.zero];
    for (final HapticSegment(:length, :isOn) in pattern.steps) {
      // The motor is on at the even places.
      if (isOn == lengths.length.isOdd) {
        lengths.last += length;
      } else {
        lengths.add(length);
      }
    }
    return lengths;
  }

  /// Nothing: the motor needs no warning.
  @override
  void prepare(HapticKind kind) {}

  @override
  void play(HapticKind kind) => _play(_lengthsOf(kind));

  @override
  void playPattern(HapticPattern pattern) {
    if (pattern.steps.isNotEmpty) _play(_patternOf(pattern));
  }

  @override
  HapticPatternSupport get patternSupport => HapticPatternSupport.timed;

  void _play(List<Duration> lengths) {
    if (lengths.isEmpty) return;
    _vibrate([
      for (final length in lengths) (length.inMicroseconds / 1000).ceil(),
    ]);
  }
}
