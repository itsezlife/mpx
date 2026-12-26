import 'dart:async';

import 'package:mpx_cues/src/sample/sample_hands.dart';
import 'package:mpx_cues/src/sample/sample_player.dart';
import 'package:mpx_cues/src/sample/sample_policy.dart';
import 'package:mpx_cues/src/sample/sample_source.dart';

/// A [SampleHands] without a platform: samples open at once, or when the test
/// says so, and sound until the test ends them.
final class FakeSampleHands implements SampleHands {
  /// Creates fake hands. The sources in [broken] cannot be opened.
  FakeSampleHands({Set<SampleSource> broken = const {}}) : broken = {...broken};

  /// The sources that cannot be opened.
  final Set<SampleSource> broken;

  /// Whether [load] waits for [answerNext].
  bool holdsLoads = false;

  /// Whether the platform starts what it is asked to play.
  bool startsVoices = true;

  @override
  RingerMode ringer = RingerMode.normal;

  @override
  bool isQuiet = false;

  /// Every source asked for, oldest first.
  final List<SampleSource> loads = [];

  /// Every play asked for, oldest first.
  final List<FakeSampleVoice> voices = [];

  final Set<SampleSource> _open = {};
  final List<Completer<void>> _held = [];
  bool _isDisposed = false;

  /// Whether [dispose] ran.
  bool get isDisposed => _isDisposed;

  /// The sources open now.
  Set<SampleSource> get open => Set.unmodifiable(_open);

  /// The voices that sound now, oldest first.
  List<FakeSampleVoice> get sounding => [
    for (final voice in voices)
      if (!voice._ended.isCompleted) voice,
  ];

  @override
  Future<bool> load(SampleSource source) async {
    if (_isDisposed) return false;
    loads.add(source);
    if (holdsLoads) {
      final turn = Completer<void>();
      _held.add(turn);
      await turn.future;
    }
    if (_isDisposed || broken.contains(source)) return false;
    _open.add(source);
    return true;
  }

  /// Carries out the oldest load that waits.
  void answerNext() => _held.removeAt(0).complete();

  @override
  void unload(SampleSource source) {
    _open.remove(source);
    for (final voice in sounding) {
      if (voice.source == source) voice.stop();
    }
  }

  @override
  FakeSampleVoice play(
    SampleSource source, {
    required double volume,
    SampleUse use = SampleUse.feedback,
  }) {
    final voice = FakeSampleVoice._(source, volume, use);
    voices.add(voice);
    if (!startsVoices || !_open.contains(source)) voice._ended.complete(false);
    return voice;
  }

  /// Loses everything that is open, as the platform does when its sound
  /// service dies.
  void loseService() {
    _open.clear();
    for (final voice in sounding) {
      voice.stop();
    }
  }

  @override
  Future<void> dispose() async {
    _isDisposed = true;
    loseService();
    for (final turn in _held) {
      turn.complete();
    }
    _held.clear();
  }
}

/// A play asked of [FakeSampleHands].
final class FakeSampleVoice implements SampleVoice {
  FakeSampleVoice._(this.source, this.volume, this.use);

  /// What was played.
  final SampleSource source;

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
