import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpx_capture/src/voice/voice_record_policy.dart';
import 'package:mpx_core/mpx_core.dart';

/// Makes the beginning and the end of a recording silent and soft, as a
/// [VoiceRecordPolicy] says. The sound stays as long as it was.
final class VoiceShaping {
  /// Creates the shaping of one recording. One that goes on after another take
  /// has no beginning of its own.
  VoiceShaping(VoiceRecordPolicy policy, {bool hasBeginning = true})
    : _silent = hasBeginning ? samplesIn(policy.silentHead) : 0,
      _fadeIn = hasBeginning ? samplesIn(policy.fadeIn) : 0,
      _fadeOut = samplesIn(policy.fadeOut);

  /// How many samples [duration] has.
  static int samplesIn(Duration duration) =>
      duration.inMicroseconds *
      OggOpusCodec.sampleRate ~/
      Duration.microsecondsPerSecond;

  /// How long [samples] samples are.
  static Duration durationOf(int samples) => Duration(
    microseconds:
        samples * Duration.microsecondsPerSecond ~/ OggOpusCodec.sampleRate,
  );

  final int _silent;
  final int _fadeIn;
  final int _fadeOut;
  int _position = 0;
  Float32List _held = Float32List(0);

  /// Takes the next [block]; gives what can no longer be the end.
  Float32List add(Float32List block) {
    final shaped = _begin(block);
    if (_fadeOut == 0) return shaped;
    final all = Float32List(_held.length + shaped.length)
      ..setAll(0, _held)
      ..setAll(_held.length, shaped);
    final ready = math.max(all.length - _fadeOut, 0);
    _held = all.sublist(ready);
    return Float32List.sublistView(all, 0, ready);
  }

  /// The end, fading.
  Float32List finish() {
    final end = _held;
    _held = Float32List(0);
    for (var i = 0; i < end.length; i++) {
      end[i] *= (end.length - 1 - i) / end.length;
    }
    return end;
  }

  Float32List _begin(Float32List block) {
    final from = _position;
    _position += block.length;
    if (from >= _silent + _fadeIn) return block;
    return Float32List.fromList([
      for (final (i, sample) in block.indexed)
        switch (from + i - _silent) {
          < 0 => 0,
          final at when at < _fadeIn => sample * at / _fadeIn,
          _ => sample,
        },
    ]);
  }
}
