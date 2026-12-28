import 'dart:async';

import 'package:mpx_cues/src/sample/sample_player.dart';
import 'package:mpx_cues/src/sample/sample_source.dart';

/// A [SamplePlayer] without an arbiter or a sound: it writes down what it was
/// asked for, and a sound ends when the test says so.
final class FakeSamplePlayer implements SamplePlayer {
  /// Creates a fake player. The sources in [broken] cannot be loaded.
  FakeSamplePlayer({Set<SampleSource> broken = const {}})
    : broken = {...broken};

  /// The sources that cannot be loaded.
  final Set<SampleSource> broken;

  /// Whether what is loaded makes no sound either, as when the arbiter or the
  /// device says no.
  bool isSilent = false;

  /// Every play asked for, oldest first, those that made no sound among them.
  final List<FakeSamplePlayback> plays = [];

  final Set<SampleSource> _loaded = {};

  /// The plays that sound now, oldest first.
  List<FakeSamplePlayback> get sounding => [
    for (final playback in plays)
      if (!playback._ended.isCompleted) playback,
  ];

  @override
  Future<void> load(SampleSource source) async {
    if (!broken.contains(source)) _loaded.add(source);
  }

  @override
  bool isLoaded(SampleSource source) => _loaded.contains(source);

  @override
  void unload(SampleSource source) {
    _loaded.remove(source);
    for (final playback in sounding) {
      if (playback.source == source) playback.stop();
    }
  }

  @override
  FakeSamplePlayback play(
    SampleSource source, {
    double volume = 1,
    SampleUse use = SampleUse.feedback,
  }) {
    final playback = FakeSamplePlayback._(source, volume, use);
    plays.add(playback);
    if (!isLoaded(source)) {
      unawaited(load(source));
      playback._end(SampleEnd.silent);
    } else if (isSilent) {
      playback._end(SampleEnd.silent);
    }
    return playback;
  }
}

/// A play asked of a [FakeSamplePlayer].
final class FakeSamplePlayback implements SamplePlayback {
  FakeSamplePlayback._(this.source, this.volume, this.use);

  /// What was played.
  final SampleSource source;

  /// How loud.
  final double volume;

  /// What for.
  final SampleUse use;

  final Completer<SampleEnd> _ended = Completer();

  @override
  Future<SampleEnd> get ended => _ended.future;

  /// Lets the sound come to its end.
  void finish() => _end(SampleEnd.finished);

  @override
  void stop() => _end(SampleEnd.stopped);

  void _end(SampleEnd end) {
    if (!_ended.isCompleted) _ended.complete(end);
  }
}
