import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:http_bytes_cache/native_reader.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/backend/picture_in_picture.dart';
import 'package:mpx_player/src/backend/player_backend.dart';
import 'package:mpx_player/src/backend/player_engine_table.dart';
import 'package:mpx_player/src/frames/player_frame_reader.dart';
import 'package:mpx_player/src/native/native_player_backend.dart'
    show PlayerSourceWatch;
import 'package:mpx_player/src/native/player_messages.g.dart';
import 'package:mpx_player/src/pcm/pcm_player.dart';
import 'package:mpx_player/src/pcm/pcm_sound_output.dart';
import 'package:mpx_player/src/pcm/pcm_source_bytes.dart';
import 'package:mpx_player/src/pcm/pcm_source_stream.dart';
import 'package:mpx_player/src/player/player_diagnostics.dart';
import 'package:mpx_player/src/player/player_state.dart';
import 'package:mpx_player/src/source/player_source.dart';

/// Reads the whole of a source; ends with an error once it is cancelled.
typedef PcmSourceReader =
    Future<Uint8List> Function(PlayerSource source, CancelToken cancel);

/// Players of Ogg/Opus files on iOS and macOS, whose own player does not read
/// them: the file is decoded on a thread of its own, played faster or slower
/// without a change of pitch, and heard through an output of the player's own.
///
/// A player whose `use` has no picture and an Ogg type is made here; which one
/// a host asks is `PlayerEngineTable`'s to say. Any source is taken as an Ogg
/// file, and media that is none fails.
///
/// With the bytes cache's native readers a file is ready with its first bytes
/// and its last: it plays from what is there, is `buffering` where something is
/// missing, and is fetched where it is sought to. Bytes that do not come fail it
/// once it stands at them. Without the readers, and from the device itself, a
/// file is read whole first. What was read stays in the bytes cache.
///
/// It leaves the platform's sound state alone, and what it is told by `arbiter`
/// it does: after the platform's sound service was lost its players go on in
/// new outputs. A player whose device goes away goes on through the platform's
/// choice, unless the arbiter has paused it.
///
/// Its players change no pitch with the speed, draw nothing, and so have no
/// frames, colour changes or picture in picture.
final class PcmPlayerBackend implements PlayerBackend {
  /// Creates the backend: [files] reads an Ogg/Opus file (`mpx_opus` brings
  /// one), [ranged] is the bytes cache, [sourcesOf] says where a content is and
  /// [arbiter] is the app's own, which stays the host's to dispose.
  ///
  /// [readers], over the same [ranged], let a file play while it arrives; leave
  /// them out where every file is to be read whole, or where
  /// `NativeRangedReaders.isAvailable` is false.
  ///
  /// [watchSource] is told of the bytes as they land, as a
  /// `NativePlayerBackend`'s is; [output] is for a test, or a host that wants
  /// another start limit.
  PcmPlayerBackend({
    required NativeSoundFiles files,
    required RangedBytes ranged,
    required PlayerSourcesOf sourcesOf,
    required SoundArbiter arbiter,
    NativeRangedReaders? readers,
    PlayerSourceWatch? watchSource,
    PcmOutput output = const PcmOutput(),
  }) : this.over(
         files: files,
         read: PcmSourceBytes(ranged, watchSource: watchSource).read,
         stream: readers == null
             ? null
             : (source, cancel) => PcmSourceStream.open(
                 readers,
                 source,
                 cancel,
                 watchSource: watchSource,
               ),
         sourcesOf: sourcesOf,
         arbiter: arbiter,
         host: PlayerHostApi(),
         output: output,
       );

  /// Creates the backend over [host], a stand-in for the platform side in
  /// tests, and [read] for the bytes cache.
  @visibleForTesting
  PcmPlayerBackend.over({
    required NativeSoundFiles files,
    required PcmSourceReader read,
    required PlayerSourcesOf sourcesOf,
    required this.arbiter,
    required PlayerHostApi host,
    PcmStreamOpener? stream,
    PcmOutput output = const PcmOutput(),
  }) : _files = files,
       _read = read,
       _stream = stream,
       _sourcesOf = sourcesOf,
       _host = host,
       _output = output {
    arbiter.addResetListener(_reopen);
    _lifecycle = AppLifecycleListener(onHide: _onHide);
  }

  final NativeSoundFiles _files;
  final PcmSourceReader _read;
  final PcmStreamOpener? _stream;
  final PlayerSourcesOf _sourcesOf;
  final PlayerHostApi _host;
  final PcmOutput _output;
  late final AppLifecycleListener _lifecycle;
  bool _isDisposed = false;
  final Set<_PcmPlayerEngine> _engines = {};

  /// The native players of its engines, for a test that has something happen
  /// to one.
  @visibleForTesting
  Iterable<PcmPlayer> get players => [
    for (final engine in _engines) ?engine._player,
  ];

  @override
  final SoundArbiter arbiter;

  @override
  PlayerEngine create(
    MediaKey key, {
    bool withEffects = false,
    PlayerEngineUse use = const PlayerEngineUse(),
  }) {
    final engine = _PcmPlayerEngine(this, key, use);
    _engines.add(engine);
    return engine;
  }

  @override
  AdjustSupport get effects => AdjustSupport.none;

  @override
  PlayerFrameReader openFrames(MediaKey key) => _NoFrames();

  @override
  final PictureInPicture pictureInPicture = NoPictureInPicture();

  // The outputs opened before it died without a word.
  void _reopen() {
    for (final player in players) {
      player.reopenOutput();
    }
  }

  void _onHide() {
    for (final engine in _engines.toList()) {
      if (engine.use.playsInBackground ?? true) continue;
      if (engine.state.value.playing) engine.pause();
    }
  }

  /// Disposes every engine. Idempotent.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _lifecycle.dispose();
    arbiter.removeResetListener(_reopen);
    for (final engine in _engines.toList()) {
      engine.dispose();
    }
  }
}

final class _PcmPlayerEngine implements PlayerEngine {
  _PcmPlayerEngine(this._backend, this.key, this.use);

  final PcmPlayerBackend _backend;
  final MediaKey key;
  final PlayerEngineUse use;
  final ValueNotifier<PlayerState> _state = ValueNotifier(const PlayerState());
  final CancelToken _cancel = CancelToken();

  // Both from the moment it is ready until it fails or is disposed.
  PcmPlayer? _player;
  PcmSoundOutput? _sound;

  // Null for a file that was read whole.
  PcmSourceStream? _stream;

  // Where it stands while there is no player.
  Duration? _at;
  String? _device;
  bool _isDisposed = false;

  PlayerPhase get _phase => _state.value.phase;

  @override
  ValueListenable<PlayerState> get state => _state;

  @override
  int? get soundOutput => _sound?.id;

  static int _toSamples(Duration time) =>
      (time.inMicroseconds *
              OggOpusCodec.sampleRate /
              Duration.microsecondsPerSecond)
          .round();

  static Duration _toTime(int samples) => Duration(
    microseconds:
        (samples * Duration.microsecondsPerSecond / OggOpusCodec.sampleRate)
            .round(),
  );

  @override
  Duration get position => switch (_player) {
    // The last sounds are still on their way out then.
    _? when _phase == PlayerPhase.ended => _state.value.duration!,
    final player? => _toTime(player.position),
    null => _at ?? Duration.zero,
  };

  @override
  void prepare({Duration startAt = Duration.zero}) {
    if (_isDisposed || _phase != PlayerPhase.idle) return;
    _at ??= startAt.isNegative ? Duration.zero : startAt;
    _state.value = _state.value.copyWith(phase: PlayerPhase.preparing);
    unawaited(_open());
  }

  Future<void> _open() async {
    PcmPlayer? player;
    PcmSourceStream? stream;
    try {
      final sources = await _backend._sourcesOf(key);
      if (_isDisposed) return;
      final source = _choose(sources);
      if (source == null) return _fail('No source of $key plays here');
      final NativeSoundFile file;
      final files = _backend._files;
      if ((_backend._stream, files) case (
        final open?,
        final NativeSoundStreams files,
      ) when source.kind != PlayerSourceKind.local) {
        stream = await open(source.request, _cancel);
        file = await stream.openFile(files);
      } else {
        final bytes = await _backend._read(source, _cancel);
        if (_isDisposed) return;
        file = files.openNative(bytes);
      }
      player = PcmPlayer.open(file, output: _backend._output);
      final sound = await PcmSoundOutput.of(player, host: _backend._host);
      if (_isDisposed) return await _release(player, sound, stream);
      _ready(player, sound, stream);
    } on Object catch (error) {
      if (_player == null) {
        unawaited(stream?.close());
        unawaited(player?.dispose());
      }
      if (!_isDisposed) _fail('Opening $key failed: $error');
    }
  }

  // One whose type this path is for; a host may not know the type of its only
  // one.
  static PlayerSource? _choose(List<PlayerSource> sources) {
    final whole = sources.where(
      (source) => source.kind != PlayerSourceKind.hls,
    );
    return whole
            .where(
              (source) =>
                  PlayerEngineTable.$Apple.engineFor(
                    SoundKind.voiceMessage,
                    source.mimeType,
                  ) ==
                  PlayerEngineKind.pcm,
            )
            .firstOrNull ??
        whole.firstOrNull;
  }

  // Takes the wishes that came while it opened.
  void _ready(PcmPlayer player, PcmSoundOutput sound, PcmSourceStream? stream) {
    _player = player;
    _sound = sound;
    _stream = stream;
    player.events.listen(_heard);
    final PlayerState(:playing, :speed, :volume) = _state.value;
    player
      ..setSpeed(speed)
      ..setVolume(volume)
      ..seek(_toSamples(_at!));
    if (_device case final device?) player.setDevice(device);
    if (playing) player.play();
    final duration = _toTime(player.length);
    _state.value = _state.value.copyWith(
      phase: player.isWaiting ? PlayerPhase.buffering : PlayerPhase.ready,
      duration: duration,
      buffered: _bufferedOf(duration),
    );
    stream?.feed(
      player,
      onChanged: () =>
          _state.value = _state.value.copyWith(buffered: _bufferedOf(duration)),
      onFailed: (error) => _fail('$error'),
    );
  }

  // By the share of the bytes: a file does not say when a byte is heard, and
  // speech and music alike take about the same of them all along.
  List<PlayerTimeRange> _bufferedOf(Duration duration) => [
    for (final (start, end) in _stream?.there ?? const [(0.0, 1.0)])
      PlayerTimeRange(duration * start, duration * end),
  ];

  void _heard(PcmPlayerEvent event) {
    final player = _player;
    if (player == null) return;
    switch (event) {
      case PcmPlayerEvent.ended when !player.isAtEnd:
        // Sought before this came. The end has stopped it, not the host.
        if (_state.value.playing) player.play();
      case PcmPlayerEvent.ended when _state.value.looping:
        player.seek(0);
        if (_state.value.playing) player.play();
      case PcmPlayerEvent.ended:
        _state.value = _state.value.copyWith(phase: PlayerPhase.ended);
      case PcmPlayerEvent.noOutput when !player.isPlaying:
        _state.value = _state.value.copyWith(playing: false, isRefused: true);
      case PcmPlayerEvent.unreadable:
        _fail('The file of $key cannot be read any further');
      case PcmPlayerEvent.waits when _phase == PlayerPhase.ready:
        _state.value = _state.value.copyWith(phase: PlayerPhase.buffering);
      case PcmPlayerEvent.goesOn when _phase == PlayerPhase.buffering:
        _state.value = _state.value.copyWith(phase: PlayerPhase.ready);
      case PcmPlayerEvent.noOutput:
      case PcmPlayerEvent.outputLost:
      case PcmPlayerEvent.waits:
      case PcmPlayerEvent.goesOn:
        break;
    }
  }

  void _fail(String error) {
    PlayerDiagnostics.log('PCM engine ($key): $error');
    _close();
    _state.value = _state.value.copyWith(
      phase: PlayerPhase.failed,
      buffered: const [],
      error: error,
    );
  }

  void _close() {
    _at = position;
    final player = _player;
    final sound = _sound;
    final stream = _stream;
    _player = null;
    _sound = null;
    _stream = null;
    if (player != null) unawaited(_release(player, sound!, stream));
  }

  static Future<void> _release(
    PcmPlayer player,
    PcmSoundOutput sound,
    PcmSourceStream? stream,
  ) async {
    player.pause();
    unawaited(stream?.close());
    try {
      await sound.remove();
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'mpx_player',
          context: ErrorDescription('while closing a PCM player'),
        ),
      );
    }
    // Not before: until then the platform may call it from any thread.
    await player.dispose();
  }

  @override
  void play() {
    if (_isDisposed) return;
    final player = _player;
    final isAtEnd = player != null && position >= _state.value.duration!;
    if (isAtEnd) player.seek(0);
    player?.play();
    _state.value = _state.value.copyWith(
      phase: isAtEnd ? PlayerPhase.ready : null,
      playing: true,
      isRefused: false,
    );
  }

  @override
  void pause() {
    if (_isDisposed) return;
    _player?.pause();
    _state.value = _state.value.copyWith(playing: false);
  }

  @override
  void seekTo(Duration position) {
    if (_isDisposed) return;
    final to = position.isNegative ? Duration.zero : position;
    final player = _player;
    if (player == null) {
      _at = to;
      return;
    }
    player.seek(_toSamples(to));
    if (_phase != PlayerPhase.ended || to >= _state.value.duration!) return;
    // The end stopped it, not the host.
    if (_state.value.playing) player.play();
    _state.value = _state.value.copyWith(phase: PlayerPhase.ready);
  }

  @override
  void setSpeed(double speed) {
    if (_isDisposed) return;
    _player?.setSpeed(speed);
    _state.value = _state.value.copyWith(speed: speed);
  }

  @override
  void setLooping({required bool looping}) {
    if (_isDisposed) return;
    _state.value = _state.value.copyWith(looping: looping);
  }

  @override
  void setVolume(double volume, {Duration over = Duration.zero}) {
    if (_isDisposed) return;
    final to = volume.clamp(0, 1).toDouble();
    _player?.setVolume(to, over: over);
    _state.value = _state.value.copyWith(volume: to);
  }

  @override
  void setOutput(SoundOutput output) {
    if (_isDisposed) return;
    _device = switch (output) {
      SoundOutput$Device(:final id) => id,
      _ => null,
    };
    _player?.setDevice(_device);
  }

  @override
  void setAdjust(AdjustPart? adjust) {}

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _cancel.cancel();
    _close();
    _backend._engines.remove(this);
  }
}

/// The frames of a file that has none.
final class _NoFrames implements PlayerFrameReader {
  bool _isReleased = false;

  @override
  Future<VideoFrame?> frameAt(
    Duration position, {
    int? maxSide,
    VideoFramePrecision precision = VideoFramePrecision.exact,
    CancellationToken? cancellation,
  }) async => _isReleased
      ? null
      : throw const VideoFrameFailed(VideoFrameFailed.unreadable);

  @override
  void release() => _isReleased = true;
}
