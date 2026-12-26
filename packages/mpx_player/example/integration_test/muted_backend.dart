import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

/// The players of another backend, all of them too low to hear whatever volume
/// they are given. Not at 0, where a platform may leave the sound out. The limit
/// of a volume is this one's own here: sound_engines_test.dart asks the players.
final class MutedBackend implements PlayerBackend {
  const MutedBackend(this._backend);

  final PlayerBackend _backend;

  @override
  PlayerEngine create(
    MediaKey key, {
    bool withEffects = false,
    PlayerEngineUse use = const PlayerEngineUse(),
  }) => _MutedEngine(
    _backend.create(key, withEffects: withEffects, use: use),
    use.loudest,
  )..setVolume(1);

  @override
  AdjustSupport get effects => _backend.effects;

  @override
  PlayerFrameReader openFrames(MediaKey key) => _backend.openFrames(key);

  @override
  SoundArbiter get arbiter => _backend.arbiter;

  @override
  PictureInPicture get pictureInPicture => _backend.pictureInPicture;
}

final class _MutedEngine implements PlayerEngine {
  _MutedEngine(this._engine, this._loudest)
    : _state = ValueNotifier(_engine.state.value) {
    _engine.state.addListener(_changed);
  }

  /// The share of a volume that is played: 60 dB less.
  static const double _share = 0.001;

  final PlayerEngine _engine;
  final double _loudest;
  final ValueNotifier<PlayerState> _state;
  double _volume = 1;

  void _changed() =>
      _state.value = _engine.state.value.copyWith(volume: _volume);

  @override
  ValueListenable<PlayerState> get state => _state;

  @override
  int? get soundOutput => _engine.soundOutput;

  @override
  Duration get position => _engine.position;

  @override
  void prepare({Duration startAt = Duration.zero}) =>
      _engine.prepare(startAt: startAt);

  @override
  void play() => _engine.play();

  @override
  void pause() => _engine.pause();

  @override
  void seekTo(Duration position) => _engine.seekTo(position);

  @override
  void setSpeed(double speed) => _engine.setSpeed(speed);

  @override
  void setLooping({required bool looping}) =>
      _engine.setLooping(looping: looping);

  @override
  void setVolume(double volume, {Duration over = Duration.zero}) {
    _volume = volume.clamp(0, _loudest).toDouble();
    _engine.setVolume(_volume * _share, over: over);
    _changed();
  }

  @override
  void setOutput(SoundOutput output) => _engine.setOutput(output);

  @override
  void setAdjust(AdjustPart? adjust) => _engine.setAdjust(adjust);

  @override
  void dispose() {
    _engine.state.removeListener(_changed);
    _engine.dispose();
  }
}
