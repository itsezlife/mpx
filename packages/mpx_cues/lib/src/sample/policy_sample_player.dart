import 'dart:async';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_cues/src/diagnostics/cue_op.dart';
import 'package:mpx_cues/src/sample/sample_hands.dart';
import 'package:mpx_cues/src/sample/sample_player.dart';
import 'package:mpx_cues/src/sample/sample_policy.dart';
import 'package:mpx_cues/src/sample/sample_source.dart';

/// The [SamplePlayer] that follows a [SamplePolicy], asks a [SoundArbiter] and
/// works through [SampleHands]. A host creates one per app.
///
/// When the arbiter says that the platform's sound service was lost, every
/// loaded sample is opened again.
final class PolicySamplePlayer implements SamplePlayer {
  /// Creates a player over [hands], which it owns.
  PolicySamplePlayer({
    required SoundArbiter arbiter,
    required SampleHands hands,
    required SamplePolicy policy,
  }) : _arbiter = arbiter,
       _hands = hands,
       _policy = policy {
    _arbiter.addResetListener(_onReset);
  }

  final SoundArbiter _arbiter;
  final SampleHands _hands;
  final SamplePolicy _policy;
  final Map<SampleSource, _Sample> _samples = {};

  /// What sounds now, the oldest first.
  final List<_Playback> _sounding = [];
  bool _isDisposed = false;

  @override
  Future<void> load(SampleSource source) {
    if (_isDisposed) return Future.value();
    final sample = _samples.putIfAbsent(source, _Sample.new);
    if (sample.isLoaded) return Future.value();
    return sample.loading ?? _open(source, sample);
  }

  @override
  bool isLoaded(SampleSource source) => _samples[source]?.isLoaded ?? false;

  @override
  void unload(SampleSource source) {
    if (_samples.remove(source) == null) return;
    for (final playback in [..._sounding]) {
      if (playback.source == source) playback.stop();
    }
    _hands.unload(source);
  }

  @override
  SamplePlayback play(
    SampleSource source, {
    double volume = 1,
    SampleUse use = SampleUse.feedback,
  }) {
    if (_isDisposed) return _silent(source, 'disposed');
    if (!isLoaded(source)) {
      unawaited(load(source));
      return _silent(source, 'not loaded');
    }
    if (use != SampleUse.askedFor &&
        _policy.silences(ringer: _hands.ringer, isQuiet: _hands.isQuiet)) {
      return _silent(source, 'device');
    }
    final playback = _Playback(source, _sounding.remove);
    final claim = _arbiter.file(
      SoundClaim(use.claim),
      onVerdict: (verdict) {
        // Its level is the one it starts with: it is over before a fade is.
        if (_levelOf(verdict) == null) playback.stop();
      },
    );
    final level = _levelOf(claim.verdict);
    if (level == null) {
      // A late tick is worse than none, so one that would have to wait is
      // given up as well.
      claim.dispose();
      return _silent(source, 'arbiter');
    }
    if (_policy.voices case final voices?) {
      while (_sounding.length >= voices) {
        _sounding.first.stop();
      }
    }
    _sounding.add(playback);
    return playback..start(
      claim,
      _hands.play(
        source,
        volume: (volume * level).clamp(0, 1).toDouble(),
        use: use,
      ),
    );
  }

  /// Ends every sound and closes every sample. Idempotent. A play later makes
  /// no sound.
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    _arbiter.removeResetListener(_onReset);
    for (final playback in [..._sounding]) {
      playback.stop();
    }
    _samples.clear();
    await _hands.dispose();
  }

  /// The share of its volume [verdict] lets a sample have, or null for none.
  static double? _levelOf(SoundVerdict verdict) => switch (verdict) {
    SoundVerdict$GoOn(:final playing) => playing ? 1 : null,
    SoundVerdict$GoOnAtLevel(:final level) => level,
    SoundVerdict$Pause() ||
    SoundVerdict$Stop() ||
    SoundVerdict$Wait() ||
    SoundVerdict$Refused() => null,
  };

  void _onReset() => _samples.forEach(_open);

  Future<void> _open(SampleSource source, _Sample sample) {
    late final Future<void> loading;
    Future<void> run() async {
      final isLoaded = await _hands.load(source);
      // Opened once more since, after a reset: that one counts.
      if (!identical(sample.loading, loading)) return sample.loading;
      sample
        ..loading = null
        ..isLoaded = isLoaded;
      if (!isLoaded) {
        MpxDiagnostics.current.emit(
          MpxEventLevel.warning,
          CueOp.sampleNotLoaded,
          fields: () => {'sample': _nameOf(source)},
        );
      }
    }

    sample.isLoaded = false;
    return sample.loading = loading = run();
  }

  SamplePlayback _silent(SampleSource source, String reason) {
    _reportSilent(source, reason);
    return const _Silent();
  }

  static void _reportSilent(SampleSource source, String reason) =>
      MpxDiagnostics.current.emit(
        MpxEventLevel.debug,
        CueOp.sampleSilent,
        fields: () => {'sample': _nameOf(source), 'reason': reason},
      );

  static String _nameOf(SampleSource source) => switch (source) {
    SampleSource$Asset(:final key) => key,
    SampleSource$File() => 'file',
  };
}

final class _Sample {
  bool isLoaded = false;
  Future<void>? loading;
}

final class _Playback implements SamplePlayback {
  _Playback(this.source, this._onOver);

  final SampleSource source;
  final void Function(_Playback playback) _onOver;
  final Completer<SampleEnd> _ended = Completer();
  SoundHandle? _claim;
  SampleVoice? _voice;

  void start(SoundHandle claim, SampleVoice voice) {
    _claim = claim;
    _voice = voice;
    unawaited(
      voice.ended.then((wasHeard) {
        if (!wasHeard && !_ended.isCompleted) {
          PolicySamplePlayer._reportSilent(source, 'platform');
        }
        _end(wasHeard ? SampleEnd.finished : SampleEnd.silent);
      }),
    );
  }

  void _end(SampleEnd end) {
    if (_ended.isCompleted) return;
    _ended.complete(end);
    _onOver(this);
    _claim?.dispose();
  }

  @override
  Future<SampleEnd> get ended => _ended.future;

  @override
  void stop() {
    if (_ended.isCompleted) return;
    _voice?.stop();
    _end(SampleEnd.stopped);
  }
}

final class _Silent implements SamplePlayback {
  const _Silent();

  @override
  Future<SampleEnd> get ended => Future.value(SampleEnd.silent);

  @override
  void stop() {}
}
