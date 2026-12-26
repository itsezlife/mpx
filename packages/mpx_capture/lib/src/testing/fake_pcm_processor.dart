import 'dart:typed_data';

import 'package:mpx_capture/src/voice/pcm_processor.dart';

/// A [PcmProcessor] that changes how loud the sound is and holds one block
/// back, as one that works on frames of its own does.
final class FakePcmProcessor implements PcmProcessor {
  /// Creates a processor that makes every sample [gain] times as loud.
  FakePcmProcessor({this.gain = 1});

  /// How many times as loud a sample comes out.
  final double gain;

  /// What the next call fails with; used up by it.
  Error? failNext;

  /// How many blocks it was given.
  int blocks = 0;

  /// Whether it was asked for its rest.
  bool isFinished = false;

  Float32List _held = Float32List(0);

  void _fail() {
    final error = failNext;
    failNext = null;
    if (error != null) throw error;
  }

  @override
  Float32List process(Float32List block) {
    blocks++;
    _fail();
    final ready = _held;
    _held = Float32List.fromList([for (final sample in block) sample * gain]);
    return ready;
  }

  @override
  Float32List finish() {
    isFinished = true;
    _fail();
    return _held;
  }
}
