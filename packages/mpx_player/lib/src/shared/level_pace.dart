import 'dart:math' as math;

import 'package:mpx_player/src/player/player_diagnostics.dart';
import 'package:mpx_player/src/shared/playback_level.dart';

/// How a slot's level comes while it plays, told once a second for the
/// diagnostics: how many readings, how many of them silence, and their range.
final class LevelPace {
  final Stopwatch _clock = Stopwatch();
  int _readings = 0;
  int _silent = 0;
  double _least = double.infinity;
  double _most = 0;

  /// A reading came to [level].
  void took(PlaybackLevel level) {
    if (!PlayerDiagnostics.enabled) return;
    _clock.start();
    _readings++;
    if (level.loudness == 0) _silent++;
    _least = math.min(_least, level.loudness);
    _most = math.max(_most, level.loudness);
    if (_clock.elapsedMilliseconds < 1000) return;
    PlayerDiagnostics.log(
      'level: $_readings readings in ${_clock.elapsedMilliseconds} ms, '
      '$_silent silent, loudness ${_least.toStringAsFixed(2)} to '
      '${_most.toStringAsFixed(2)}',
    );
    _clock.reset();
    _readings = _silent = 0;
    _least = double.infinity;
    _most = 0;
  }
}
