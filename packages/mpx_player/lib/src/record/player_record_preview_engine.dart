import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/backend/player_backend.dart';
import 'package:mpx_player/src/player/player_state.dart';

/// Plays the take of a record session's preview with the platform's player.
///
/// Every take gets an engine of its own beside the `PlayerPool`: it is in no
/// queue, takes no place of the pool's budget and asks for no audio focus,
/// since the session files its sound with the `SoundArbiter`.
///
/// A volume is set at once, whatever the way asked for.
final class PlayerRecordPreviewEngine implements RecordPreviewEngine {
  /// Creates an engine over [backend], which plays the file of a take under
  /// [keyOf] it: a `PlayerSource.local` of its path. While it plays the
  /// position is told every [interval].
  const PlayerRecordPreviewEngine({
    required PlayerBackend backend,
    required MediaKey Function(RecordedTake take) keyOf,
    this.interval = const Duration(milliseconds: 33),
  }) : _backend = backend,
       _keyOf = keyOf;

  final PlayerBackend _backend;
  final MediaKey Function(RecordedTake take) _keyOf;

  /// How often the position is told.
  final Duration interval;

  @override
  RecordPreviewTrack open(RecordedTake take) =>
      _Track(_backend.create(_keyOf(take)), take.kind, interval);
}

final class _Track implements RecordPreviewTrack {
  _Track(this._engine, this._kind, this._interval) {
    _engine.state.addListener(_onEngine);
    _engine.prepare();
  }

  final PlayerEngine _engine;
  final RecordKind _kind;
  final Duration _interval;
  final ValueNotifier<RecordPreviewState> _state = ValueNotifier(
    const RecordPreviewState(),
  );
  PlayerPhase _phase = PlayerPhase.idle;
  Timer? _timer;
  bool _isClosed = false;

  @override
  ValueListenable<RecordPreviewState> get state => _state;

  void _onEngine() {
    if (_isClosed) return;
    final engine = _engine.state.value;
    final isNew = engine.phase != _phase;
    _phase = engine.phase;
    final moves = engine.playing && engine.phase == PlayerPhase.ready;
    if (!moves) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(_interval, (_) => _tell(_engine.position));
    }
    _tell(
      null,
      stand: switch (engine.phase) {
        PlayerPhase.failed => RecordPreviewStand.failed,
        // Told once: a seek may have left the end since.
        PlayerPhase.ended when isNew => RecordPreviewStand.ended,
        _ => null,
      },
    );
  }

  RecordPicture? _pictureOf(PlayerState engine) {
    if (_kind != RecordKind.round || !engine.firstFrameRendered) return null;
    if (engine case PlayerState(:final textureId?, :final videoSize?)) {
      return RecordPicture(
        textureId: textureId,
        size: MediaDimensions(
          videoSize.width.round(),
          videoSize.height.round(),
        ),
        quarterTurns: engine.quarterTurns,
      );
    }
    return null;
  }

  void _tell(Duration? position, {RecordPreviewStand? stand}) {
    if (_isClosed) return;
    final before = _state.value;
    _state.value = RecordPreviewState(
      stand: stand ?? before.stand,
      position: position ?? before.position,
      picture: _pictureOf(_engine.state.value),
    );
  }

  @override
  void play() {
    if (!_isClosed) _engine.play();
  }

  @override
  void pause() {
    if (_isClosed) return;
    if (_timer != null) _tell(_engine.position);
    _engine.pause();
  }

  @override
  void seek(Duration position) {
    if (_isClosed) return;
    _engine.seekTo(position);
    _tell(
      position,
      stand: _state.value.stand == RecordPreviewStand.failed
          ? null
          : RecordPreviewStand.open,
    );
  }

  @override
  void setVolume(double volume, {Duration fade = Duration.zero}) {
    if (!_isClosed) _engine.setVolume(volume);
  }

  @override
  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    _timer?.cancel();
    _engine.state.removeListener(_onEngine);
    _engine.dispose();
  }
}
