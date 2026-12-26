import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpx_capture/src/voice/voice_record_policy.dart';
import 'package:mpx_capture/src/voice/voice_shaping.dart';

/// The level of a sound, 0 to 1, on the scale of a [VoiceRecordPolicy].
final class VoiceLevelMeter {
  /// Creates a meter.
  VoiceLevelMeter(VoiceRecordPolicy policy)
    : _window = math.max(VoiceShaping.samplesIn(policy.levelWindow), 1),
      _full = policy.fullLevel;

  final int _window;
  final double _full;
  double _sum = 0;
  int _count = 0;

  /// Takes the next samples; the level of the last window they fill, or null
  /// when they fill none.
  double? add(Float32List samples) {
    double? level;
    for (final sample in samples) {
      _sum += sample * sample;
      if (++_count < _window) continue;
      level = math.min(math.sqrt(_sum / _count) / _full, 1);
      reset();
    }
    return level;
  }

  /// Begins a new window.
  void reset() {
    _sum = 0;
    _count = 0;
  }
}
