import 'dart:async';
import 'dart:typed_data';

import 'package:mpx_cues/src/sample/decoded/sample_output.dart';
import 'package:mpx_cues/src/sample/sample_hands.dart';
import 'package:mpx_cues/src/sample/sample_player.dart';

/// A [SampleOutput] without a platform: a sample is the file it came from, and
/// sounds until the test ends it.
final class FakeSampleOutput implements SampleOutput<Uint8List> {
  /// Creates an output that cannot read the files [isBroken] says.
  FakeSampleOutput({bool Function(Uint8List file) isBroken = _never})
    : _isBroken = isBroken;

  static bool _never(Uint8List file) => false;

  final bool Function(Uint8List file) _isBroken;

  /// Whether the platform lets it sound.
  bool isAllowed = true;

  /// Every play asked for, oldest first.
  final List<FakeOutputVoice> voices = [];

  /// The samples given back, oldest first.
  final List<Uint8List> released = [];

  /// Whether [dispose] ran.
  bool isDisposed = false;

  /// The voices that sound now, oldest first.
  List<FakeOutputVoice> get sounding => [
    for (final voice in voices)
      if (!voice._ended.isCompleted) voice,
  ];

  @override
  Future<Uint8List?> decode(Uint8List file) async =>
      isDisposed || _isBroken(file) ? null : file;

  @override
  FakeOutputVoice play(
    Uint8List sample, {
    required double volume,
    SampleUse use = SampleUse.feedback,
  }) {
    final voice = FakeOutputVoice._(sample, volume, use);
    voices.add(voice);
    if (isDisposed || !isAllowed) voice._ended.complete(false);
    return voice;
  }

  @override
  void release(Uint8List sample) => released.add(sample);

  @override
  Future<void> dispose() async {
    isDisposed = true;
    for (final voice in sounding) {
      voice.stop();
    }
  }
}

/// A play asked of a [FakeSampleOutput].
final class FakeOutputVoice implements SampleVoice {
  FakeOutputVoice._(this.sample, this.volume, this.use);

  /// What was played.
  final Uint8List sample;

  /// How loud.
  final double volume;

  /// What for.
  final SampleUse use;

  final Completer<bool> _ended = Completer();

  @override
  Future<bool> get ended => _ended.future;

  /// Lets the sound come to its end.
  void finish() => stop();

  @override
  void stop() {
    if (!_ended.isCompleted) _ended.complete(true);
  }
}
