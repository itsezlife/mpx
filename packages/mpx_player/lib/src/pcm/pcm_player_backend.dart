import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:http_bytes_cache/native_reader.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/backend/picture_in_picture.dart';
import 'package:mpx_player/src/backend/player_backend.dart';
import 'package:mpx_player/src/backend/player_engine_table.dart';
import 'package:mpx_player/src/frames/no_frame_reader.dart';
import 'package:mpx_player/src/frames/player_frame_reader.dart';
import 'package:mpx_player/src/native/native_player_backend.dart'
    show PlayerSourceWatch;
import 'package:mpx_player/src/native/player_messages.g.dart';
import 'package:mpx_player/src/pcm/pcm_outlet.dart';
import 'package:mpx_player/src/pcm/pcm_player.dart';
import 'package:mpx_player/src/pcm/pcm_source_bytes.dart';
import 'package:mpx_player/src/pcm/pcm_source_stream.dart';
import 'package:mpx_player/src/player/player_diagnostics.dart';
import 'package:mpx_player/src/player/player_op.dart';
import 'package:mpx_player/src/player/player_state.dart';
import 'package:mpx_player/src/source/player_source.dart';

/// Reads the whole of a source; ends with an error once it is cancelled.
typedef PcmSourceReader =
    Future<Uint8List> Function(PlayerSource source, CancelToken cancel);

/// Players of the files the platform's own player does not read, or that has
/// none: Ogg/Opus on iOS and macOS, that and music on Windows and Linux. The
/// file is decoded on a thread of its own, played faster or slower without a
/// change of pitch, and heard through an output of the player's own, or through
/// the one the whole app has on the desktop.
///
/// A player whose `use` has no picture and an Ogg type is made here; which one
/// a host asks is `PlayerEngineTable`'s to say. A source of no type this is for
/// is taken as an Ogg file, and media that is none fails.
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
  /// [layer] is the app's one sound device layer, `DesktopSoundHands.layer` of
  /// the hands its arbiter has: Windows and Linux need it, and without it a
  /// player opens an output of its own, on iOS and macOS alone. [plainFiles],
  /// `PlainSoundFiles` there, reads the WAV, MP3 and FLAC files; without it they
  /// are not for this backend.
  ///
  /// [table] is the host's own `PlayerBackends.table`, by which it picks the
  /// source to play when a content has several; without it, whatever [files] and
  /// [plainFiles] read.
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
    NativeSoundFiles? plainFiles,
    SoundDeviceLayer? layer,
    PlayerEngineTable table = PlayerEngineTable.$Desktop,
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
         plainFiles: plainFiles,
         layer: layer,
         table: table,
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
    NativeSoundFiles? plainFiles,
    SoundDeviceLayer? layer,
    PlayerEngineTable table = PlayerEngineTable.$Desktop,
    PcmOutput output = const PcmOutput(),
  }) : _files = files,
       _table = table,
       _plainFiles = plainFiles,
       _layer = layer,
       _read = read,
       _stream = stream,
       _sourcesOf = sourcesOf,
       _host = host,
       _output = output {
    arbiter.addResetListener(_reopen);
    _lifecycle = AppLifecycleListener(onHide: _onHide);
  }

  final NativeSoundFiles _files;
  final NativeSoundFiles? _plainFiles;
  final SoundDeviceLayer? _layer;
  final PlayerEngineTable _table;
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
    for (final engine in _engines) ?engine._outlet?.player,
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
  PlayerFrameReader openFrames(MediaKey key) => NoFrameReader();

  @override
  final PictureInPicture pictureInPicture = NoPictureInPicture();

  // What reads a file of [mimeType], null for nothing. Whether one is to be
  // read here is the table's to say, for any kind.
  NativeSoundFiles? _filesOf(String mimeType) {
    final isHere = SoundKind.values.any(
      (kind) => _table.engineFor(kind, mimeType) == PlayerEngineKind.pcm,
    );
    if (!isHere) return null;
    return PlayerEngineTable.$isPlain(mimeType) ? _plainFiles : _files;
  }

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

final class _PcmPlayerEngine implements SoundTapEngine {
  _PcmPlayerEngine(this._backend, this.key, this.use) {
    _state.addListener(() {
      final isPlaying = _state.value.playing;
      if (isPlaying == _wasPlaying) return;
      _wasPlaying = isPlaying;
      if (_tap != null) _listen();
    });
  }

  final PcmPlayerBackend _backend;
  final MediaKey key;
  final PlayerEngineUse use;
  final ValueNotifier<PlayerState> _state = ValueNotifier(const PlayerState());
  final CancelToken _cancel = CancelToken();

  // From the moment it is ready until it fails or is disposed.
  PcmOutlet? _outlet;

  // Null for a file that was read whole.
  PcmSourceStream? _stream;

  // Where it stands while there is no player.
  Duration? _at;
  String? _device;
  PlayerSoundTap? _tap;
  Timer? _tapping;
  bool _wasPlaying = false;
  bool _isDisposed = false;

  // The end has stopped it, and its last sound is still on its way out.
  bool _isLeaving = false;

  PlayerPhase get _phase => _state.value.phase;

  @override
  ValueListenable<PlayerState> get state => _state;

  @override
  int? get soundOutput => _outlet?.id;

  PcmPlayer? get _player => _outlet?.player;

  @override
  Duration get position => switch (_player) {
    // The last sounds are still on their way out then.
    _? when _phase == PlayerPhase.ended => _state.value.duration!,
    final player? => SampleTime.durationOf(player.position),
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
    PcmSourceStream? stream;
    try {
      final sources = await _backend._sourcesOf(key);
      if (_isDisposed) return;
      final chosen = _choose(sources);
      if (chosen == null) return _fail('No source of $key plays here');
      final (source, files) = chosen;
      final NativeSoundFile file;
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
      final outlet = switch (_backend._layer) {
        final layer? => PcmLayerOutlet(file, layer),
        null => await PcmOwnOutlet.open(
          file,
          output: _backend._output,
          host: _backend._host,
        ),
      };
      if (_isDisposed) return await _release(outlet, stream);
      _ready(outlet, stream);
    } on Object catch (error, stackTrace) {
      if (_outlet == null) unawaited(stream?.close());
      if (_isDisposed) return;
      MpxDiagnostics.current.emit(
        MpxEventLevel.error,
        PlayerOp.fileNotOpened,
        mediaKey: key,
        error: error,
        stackTrace: stackTrace,
      );
      _fail('Opening $key failed: $error');
    }
  }

  // One whose type this path is for; a host may not know the type of its only
  // one, which is an Ogg file then.
  (PlayerSource, NativeSoundFiles)? _choose(List<PlayerSource> sources) {
    final whole = sources.where(
      (source) => source.kind != PlayerSourceKind.hls,
    );
    for (final source in whole) {
      if (_backend._filesOf(source.mimeType) case final files?) {
        return (source, files);
      }
    }
    return switch (whole.firstOrNull) {
      final source? => (source, _backend._files),
      null => null,
    };
  }

  // Takes the wishes that came while it opened.
  void _ready(PcmOutlet outlet, PcmSourceStream? stream) {
    final player = outlet.player;
    _outlet = outlet;
    _stream = stream;
    outlet.events.listen(_heard);
    final PlayerState(:playing, :speed, :volume) = _state.value;
    player
      ..setSpeed(speed)
      ..setVolume(volume)
      ..seek(SampleTime.samplesIn(_at!));
    if (_device case final device?) player.setDevice(device);
    if (playing) _sound();
    final duration = SampleTime.durationOf(player.length);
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
        if (_state.value.playing) _sound();
      case PcmPlayerEvent.ended when _state.value.looping:
        player.seek(0);
        if (_state.value.playing) _sound();
      case PcmPlayerEvent.ended:
        // What was handed over last is still to be heard.
        _isLeaving = true;
      case PcmPlayerEvent.heard when !_isLeaving:
        break;
      case PcmPlayerEvent.heard when _state.value.looping:
        _isLeaving = false;
        player.seek(0);
        if (_state.value.playing) _sound();
      case PcmPlayerEvent.heard:
        _isLeaving = false;
        _outlet?.pause();
        _state.value = _state.value.copyWith(phase: PlayerPhase.ended);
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
    final outlet = _outlet;
    final stream = _stream;
    _outlet = null;
    _stream = null;
    if (outlet != null) unawaited(_release(outlet, stream));
  }

  static Future<void> _release(PcmOutlet outlet, PcmSourceStream? stream) {
    unawaited(stream?.close());
    return outlet.close();
  }

  void _sound() => _outlet?.play(
    onUnheard: () =>
        _state.value = _state.value.copyWith(playing: false, isRefused: true),
  );

  @override
  void play() {
    if (_isDisposed) return;
    final player = _player;
    final isAtEnd = player != null && position >= _state.value.duration!;
    if (isAtEnd) player.seek(0);
    _isLeaving = false;
    _sound();
    _state.value = _state.value.copyWith(
      phase: isAtEnd ? PlayerPhase.ready : null,
      playing: true,
      isRefused: false,
    );
  }

  @override
  void pause() {
    if (_isDisposed) return;
    _outlet?.pause();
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
    player.seek(SampleTime.samplesIn(to));
    if (_isLeaving) {
      _isLeaving = false;
      if (_state.value.playing) _sound();
      return;
    }
    if (_phase != PlayerPhase.ended || to >= _state.value.duration!) return;
    // The end stopped it, not the host.
    if (_state.value.playing) _sound();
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
    final to = volume.clamp(0, use.loudest).toDouble();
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
  void tapSound(PlayerSoundTap? tap) {
    if (_isDisposed || !use.tapsSound) return;
    _tap = tap;
    _listen();
  }

  // Reads the sound while there is some to read. Whoever changes the state
  // calls it by that.
  void _listen() {
    final tap = _tap;
    _tapping?.cancel();
    _tapping = null;
    if (tap == null || _isDisposed || !_state.value.playing) return;
    _tapping = Timer.periodic(tap.every, (_) {
      final sound = _player?.recent(tap.samples);
      if (sound != null && sound.isNotEmpty) tap.onSound(sound);
    });
  }

  @override
  void setAdjust(AdjustPart? adjust) {}

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _tapping?.cancel();
    _cancel.cancel();
    _close();
    _backend._engines.remove(this);
  }
}

/// The frames of a file that has none.
