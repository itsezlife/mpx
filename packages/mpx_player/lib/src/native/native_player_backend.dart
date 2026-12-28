import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:http_bytes_cache/native_reader.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/audio/video_sound.dart';
import 'package:mpx_player/src/backend/picture_in_picture.dart';
import 'package:mpx_player/src/backend/player_backend.dart';
import 'package:mpx_player/src/budget/player_device.dart';
import 'package:mpx_player/src/frames/player_frame_reader.dart';
import 'package:mpx_player/src/native/native_frame_reader.dart';
import 'package:mpx_player/src/native/player_messages.g.dart';
import 'package:mpx_player/src/native/report_pace.dart';
import 'package:mpx_player/src/player/player_diagnostics.dart';
import 'package:mpx_player/src/player/player_state.dart';
import 'package:mpx_player/src/player/player_trace.dart';
import 'package:mpx_player/src/source/player_source.dart';

/// Publishes one ranged resource to the native reader and returns what
/// withdraws it.
typedef PlayerBytesPublisher =
    Future<Future<void> Function()> Function(RangedRequest request);

/// The account a player's [source] is reported to while the player reads
/// it: the bytes it holds of its total as they land, then a close when the
/// player lets it go. The host maps the source to its content
/// (`AssetCacheScope.openOutsideReader`); null when it is no content the
/// host shows.
typedef PlayerSourceWatch = AssetOutsideReader? Function(RangedRequest source);

/// Resolves one HLS playlist's bytes through the bytes cache.
typedef PlayerPlaylistLoader = Future<Uint8List> Function(BytesRequest request);

/// The platform's hardware player: Media3 ExoPlayer on Android, AVPlayer on
/// iOS and macOS, each drawing into a texture of its own and reading the
/// media's bytes natively through the bytes cache's reader of ranged
/// resources.
///
/// [sourcesOf] says where a key's bytes are ([PlayerSource]s, best first).
/// Preparing an engine publishes the chosen source to [NativeRangedReaders]
/// and hands the platform player its cache key: the player reads the cached
/// sparse file directly and blocks only on missing bytes, which the cache
/// fetches at the reader's priority. Disposing the engine withdraws the
/// publication.
///
/// The platform reports each player's state when it changes and every 100 ms
/// while it plays, with the time it read the position; [PlayerEngine.position]
/// extrapolates between reports, so reading it per frame costs no platform
/// call. It moves at the speed asked for, unless the reports measure another: a
/// player takes a new speed when it can, a while late with time-stretched
/// audio, and the playhead follows what it really does. A single report that
/// disagrees is the platform's reading, not another speed, and one that only
/// repeats the report before is a player that has not looked since. While it
/// plays it moves only forward: a report that disagrees (placed by the time it
/// was read) is made up over four tenths of a second, at most a quarter above or
/// below the rate, and a player that says it plays before its sound does, or
/// that ran out of bytes, is waited for where the playhead is. Only a seek, a
/// pause, a loop's wrap or a disagreement over half a second moves it at once.
///
/// An HLS source ([PlayerSourceKind.hls], Android only) publishes nothing up
/// front: the platform player asks for each part as it needs it. A
/// playlist is resolved through [playlists] (the whole-resource ladder,
/// revalidated by HTTP rules, served stale when the network fails) and its
/// bytes handed over; a segment is published to the native reader under its
/// own key ([BytesCacheKey.within] the stream's key) and withdrawn when the
/// player closes it. Disposing the engine withdraws what is still open.
///
/// [openFrames] reads single frames beside the players (Android's metadata
/// retriever, Apple's asset image generator), from the first source that is no
/// HLS stream.
///
/// Colour changes ([effects]) are drawn into the frames by a player created
/// with a chain.
///
/// Its players leave the platform's sound state alone: the arbiter of their
/// `PlayerPool` sees to it, or [arbiter] for a pool without one. An app with an
/// arbiter of its own gives it here too: after iOS lost its sound service, only
/// the arbiter tells that every player has to be opened anew.
///
/// Also brings the platform's picture in picture ([pictureInPicture]) and the
/// hardware probe ([device]). Without [backgroundAudio] a player pauses when the
/// app goes to the background, unless it is in picture in picture or its
/// `PlayerEngineUse` says otherwise.
///
/// A player that has not played yet (a prepared neighbour in a viewer or a
/// pager) buffers only [preparedBuffer] ahead, enough for its first frame
/// and a short start, so neighbours the user never plays cost little; it
/// buffers as usual from its first play on.
///
/// One per process: it receives the platform's reports on fixed channels.
final class NativePlayerBackend implements PlayerBackend {
  /// Creates the backend over [readers], the process's native reader.
  ///
  /// [playlists] resolves HLS playlists; it should read the store [readers]
  /// serves. Defaults to [BytesResolver.shared].
  ///
  /// [watchSource] opens, per source a player reads, the account its bytes
  /// are told to as they land, closed when the player lets the source go:
  /// the bytes a player pulls are the content's download, which a host
  /// tells its cache (`AssetCacheScope.openOutsideReader`).
  NativePlayerBackend({
    required NativeRangedReaders readers,
    required PlayerSourcesOf sourcesOf,
    IBytesResolver? playlists,
    bool backgroundAudio = false,
    PreparedBuffer preparedBuffer = PreparedBuffer.standard,
    PlayerSourceWatch? watchSource,
    SoundArbiter? arbiter,
  }) : this.over(
         host: PlayerHostApi(),
         publish: (request) async {
           final publication = await readers.publish(request);
           final resource = publication.resource;
           final reader = watchSource?.call(request);
           final watch = reader == null
               ? null
               : resource.events.listen((event) {
                   if (event is RangeLanded) {
                     reader.report(
                       resource.ranges.coveredBytes,
                       resource.totalLength,
                     );
                   }
                 });
           return () async {
             await watch?.cancel();
             reader?.close();
             await publication.close();
           };
         },
         readerApi: NativeRangedReaders.apiAddress,
         sourcesOf: sourcesOf,
         loadPlaylist: (playlists ?? BytesResolver.shared()).resolve,
         backgroundAudio: backgroundAudio,
         preparedBuffer: preparedBuffer,
         arbiter: arbiter,
       );

  /// Creates the backend over [host], a stand-in for the platform side in
  /// tests, and [frameHost] for its frame readers; [publish] and [readerApi] stand in for the native reader,
  /// [loadPlaylist] for the cache's resolver.
  @visibleForTesting
  NativePlayerBackend.over({
    required PlayerHostApi host,
    required PlayerBytesPublisher publish,
    required int readerApi,
    required PlayerSourcesOf sourcesOf,
    PlayerFrameHostApi? frameHost,
    PlayerPlaylistLoader? loadPlaylist,
    bool backgroundAudio = false,
    this.preparedBuffer = PreparedBuffer.standard,
    SoundArbiter? arbiter,
    bool receive = true,
    Stopwatch? clock,
    Timer Function(void Function() check)? startWatchdog,
  }) : _clock = clock ?? (Stopwatch()..start()),
       _startWatchdog =
           startWatchdog ??
           ((check) => Timer.periodic(_watchdogPeriod, (_) => check())),
       _host = host,
       _frameHost = frameHost ?? PlayerFrameHostApi(),
       _publish = publish,
       _readerApi = readerApi,
       _sourcesOf = sourcesOf,
       _loadPlaylist = loadPlaylist ?? BytesResolver.shared().resolve,
       _arbiter = arbiter,
       _backgroundAudio = backgroundAudio {
    arbiter?.addResetListener(_reopen);
    _receiver = _Receiver(this);
    if (receive) PlayerFlutterApi.setUp(_receiver);
    _pictureInPicture = _NativePictureInPicture(this);
    // A hot restart leaves the previous isolate's players running natively;
    // they go before anything new is created.
    _ready = _send(host.reset()).then((_) async {
      _pictureInPicture._supported =
          await _call(host.isPictureInPictureSupported) ?? false;
    });
    _device = _ready.then((_) => _probe());
    _lifecycle = AppLifecycleListener(onHide: _onHide);
  }

  // The wall clock the playheads move by between reports; a test's own.
  final Stopwatch _clock;

  /// How often the watchdog looks at the players that play.
  static const Duration _watchdogPeriod = Duration(seconds: 1);

  /// How long a player that reports playing may go without a report or
  /// without moving before the watchdog fails it.
  static const Duration stallTimeout = Duration(seconds: 3);

  final Timer Function(void Function() check) _startWatchdog;
  Timer? _watchdog;

  // Runs the watchdog while a player plays, and only then.
  void _watchAdvancing() {
    final any = _engines.values.any((engine) => engine._advancing);
    if (any && _watchdog == null && !_disposed) {
      _watchdog = _startWatchdog(_checkStalls);
    } else if (!any) {
      _watchdog?.cancel();
      _watchdog = null;
    }
  }

  void _checkStalls() {
    if (_disposed) return;
    final now = _clock.elapsed;
    for (final engine in List.of(_engines.values)) {
      engine._checkStall(now);
    }
  }

  final PlayerHostApi _host;
  final PlayerFrameHostApi _frameHost;
  final PlayerBytesPublisher _publish;
  final int _readerApi;
  final PlayerSourcesOf _sourcesOf;
  final PlayerPlaylistLoader _loadPlaylist;
  final bool _backgroundAudio;

  /// How far a player that has not played yet buffers ahead.
  final PreparedBuffer preparedBuffer;

  late final _Receiver _receiver;
  // The host's, or this backend's own once it is asked for.
  SoundArbiter? _arbiter;
  PolicySoundArbiter? _ownArbiter;
  late final _NativePictureInPicture _pictureInPicture;
  late final Future<void> _ready;
  late final Future<PlayerDevice> _device;
  late final AppLifecycleListener _lifecycle;

  final Map<int, _NativePlayerEngine> _engines = {};
  final Set<NativeFrameReader> _frameReaders = {};
  // Reports for a player whose create call has not answered yet.
  final Map<int, NativePlayerSnapshot> _early = {};
  final Set<String> _failedCodecs = {};
  final Map<int, _Stream> _streams = {};
  // The stream of each open segment, by part id.
  final Map<int, _Stream> _partStreams = {};
  int _nextStreamId = 1;
  int _nextTraceId = 1;
  int _nextPartId = 1;
  bool _disposed = false;

  /// The platform side's receiver of reports, for a test that drives the
  /// backend without a platform.
  @visibleForTesting
  PlayerFlutterApi get receiver => _receiver;

  /// What this device decodes, probed once: the input to `PlayerPool.budget`
  /// (`PlayerDevice.budget`) and to the choice of a quality.
  Future<PlayerDevice> get device => _device;

  /// The host's, if it gave one. Else [VideoSound.arbiter], this backend's to
  /// dispose. The app has one sound: once this is made it takes the place of any
  /// arbiter made before.
  @override
  SoundArbiter get arbiter =>
      _arbiter ??= (_ownArbiter = VideoSound.arbiter())
        ..addResetListener(_reopen);

  // The players made before are dead without a word: they neither play on nor
  // fail.
  void _reopen() {
    for (final engine in _engines.values.toList()) {
      engine._openAnew('the sound service was lost');
    }
  }

  @override
  PictureInPicture get pictureInPicture => _pictureInPicture;

  @override
  AdjustSupport get effects => switch (defaultTargetPlatform) {
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.macOS => VideoTone.support,
    _ => AdjustSupport.none,
  };

  @override
  PlayerEngine create(
    MediaKey key, {
    bool withEffects = false,
    PlayerEngineUse use = const PlayerEngineUse(),
  }) {
    final engine = _NativePlayerEngine(
      this,
      key,
      'e${_nextTraceId++}',
      use: use,
      hasEffects:
          withEffects && use.hasPicture && effects != AdjustSupport.none,
    );
    PlayerTrace.mark('engine', engine._trace, PlayerTrace.keyId(key));
    return engine;
  }

  @override
  PlayerFrameReader openFrames(MediaKey key) {
    final reader = NativeFrameReader(
      host: _frameHost,
      open: () => _openFrameSource(key),
      send: _send,
      onRelease: _frameReaders.remove,
    );
    if (_disposed) {
      reader.release();
    } else {
      _frameReaders.add(reader);
    }
    return reader;
  }

  Future<NativeFrameSource> _openFrameSource(MediaKey key) async {
    final device = await _device;
    final source = _choose([
      for (final source in await _sourcesOf(key))
        if (source.kind != PlayerSourceKind.hls) source,
    ], device);
    if (source == null) throw StateError('No source of $key gives frames');
    final request = source.request;
    final local = source.kind == PlayerSourceKind.local;
    final withdraw = local ? null : await _publish(request);
    return (
      source: NativePlayerSource(
        cacheKey: request.cacheKey.value,
        readerApi: _readerApi,
        mimeType: source.mimeType,
        fileUrl: local ? request.url.toString() : null,
      ),
      withdraw: withdraw,
    );
  }

  /// Disposes every engine, releases every frame reader and stops receiving
  /// reports. Idempotent.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _watchdog?.cancel();
    _watchdog = null;
    _lifecycle.dispose();
    for (final engine in _engines.values.toList()) {
      engine.dispose();
    }
    for (final reader in _frameReaders.toList()) {
      reader.release();
    }
    _arbiter?.removeResetListener(_reopen);
    if (_ownArbiter case final arbiter?) unawaited(arbiter.dispose());
    PlayerFlutterApi.setUp(null);
  }

  Future<PlayerDevice> _probe() async {
    final probe = await _call(_host.probe);
    if (probe == null) return const PlayerDevice();
    _failedCodecs.addAll(probe.failedCodecs);
    return PlayerDevice(
      decoders: [
        for (final decoder in probe.decoders)
          PlayerDecoder(
            mimeType: decoder.mimeType,
            hardware: decoder.hardware,
            maxInstances: decoder.maxInstances,
          ),
      ],
      lowRam: probe.lowRam,
      totalMemoryBytes: probe.totalMemoryBytes,
      cpuCount: probe.cpuCount,
      memoryClassMb: probe.memoryClassMb,
      performanceClass: probe.performanceClass,
      failedCodecs: probe.failedCodecs.toSet(),
      instanceCountsKnown: probe.decoders.any((d) => d.maxInstances > 0),
      containers: probe.containers.toSet(),
    );
  }

  // The first source the device can play; a source whose codec failed here
  // or whose container the platform does not open is skipped. With no probe
  // facts about a codec, the source is tried.
  PlayerSource? _choose(List<PlayerSource> sources, PlayerDevice device) {
    for (final source in sources) {
      if (!device.opensContainer(source.mimeType)) continue;
      final codec = source.codec;
      if (codec != null && _failedCodecs.contains(codec)) continue;
      final known = codec != null && device.decoders.isNotEmpty;
      if (known && !device.canDecode(codec)) continue;
      return source;
    }
    for (final source in sources) {
      if (!device.opensContainer(source.mimeType)) continue;
      final codec = source.codec;
      if (codec == null || !_failedCodecs.contains(codec)) return source;
    }
    return null;
  }

  void _onSnapshot(NativePlayerSnapshot snapshot) {
    final engine = _engines[snapshot.playerId];
    if (engine == null) {
      _early[snapshot.playerId] = snapshot;
      return;
    }
    engine._apply(snapshot);
  }

  void _register(int id, _NativePlayerEngine engine) {
    _engines[id] = engine;
    final early = _early.remove(id);
    if (early != null) engine._apply(early);
  }

  void _unregister(int id) {
    _engines.remove(id);
    _early.remove(id);
  }

  _Stream _openStream(RangedRequest request) {
    final stream = _Stream(this, _nextStreamId++, request);
    _streams[stream.id] = stream;
    return stream;
  }

  Future<NativeStreamPart> _openPart(
    int streamId,
    String url,
    bool playlist,
  ) async {
    final stream = _streams[streamId];
    if (stream == null) {
      throw StateError('Stream $streamId is closed');
    }
    return playlist ? stream.openPlaylist(url) : stream.openSegment(url);
  }

  void _closePart(int partId) {
    final stream = _partStreams.remove(partId);
    if (stream != null) unawaited(_send(stream.closePart(partId)));
  }

  // Pauses every player that does not go on in the background when the app
  // leaves the screen, unless one went into picture in picture (which hides
  // the app on the way).
  void _onHide() {
    if (_pictureInPicture.active.value != null) return;
    for (final engine in _engines.values.toList()) {
      if (engine._playing && !engine._playsInBackground) engine.pause();
    }
  }

  /// Sends a fire-and-forget command; a platform error is reported, never
  /// dropped.
  Future<void> _send(Future<void> command) => command.catchError(_report);

  Future<T?> _call<T>(Future<T> Function() query) async {
    try {
      return await query();
    } on Object catch (error, stackTrace) {
      _report(error, stackTrace);
      return null;
    }
  }

  static void _report(Object error, StackTrace stackTrace) =>
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'mpx_player',
          context: ErrorDescription('while talking to the platform player'),
        ),
      );
}

final class _Receiver implements PlayerFlutterApi {
  _Receiver(this._backend);

  final NativePlayerBackend _backend;

  @override
  void onSnapshot(NativePlayerSnapshot snapshot) {
    if (!_backend._disposed) _backend._onSnapshot(snapshot);
  }

  @override
  void onSound(int playerId, Uint8List samples) {
    if (!_backend._disposed) _backend._engines[playerId]?._heard(samples);
  }

  @override
  Future<NativeStreamPart> openStreamPart(
    int streamId,
    String url,
    bool playlist,
  ) => _backend._openPart(streamId, url, playlist);

  @override
  void closeStreamPart(int partId) => _backend._closePart(partId);

  @override
  void onPictureInPictureChange(int playerId, bool active, bool dismissed) {
    if (_backend._disposed) return;
    final pip = _backend._pictureInPicture;
    final engine = _backend._engines[playerId];
    if (active) {
      pip._active.value = engine;
      return;
    }
    if (identical(pip._active.value, engine) || engine == null) {
      pip._active.value = null;
    }
    // Closing the window stops the video, as background sound would
    // otherwise play on with nothing to show it.
    if (dismissed) engine?.pause();
  }
}

final class _NativePictureInPicture implements PictureInPicture {
  _NativePictureInPicture(this._backend);

  final NativePlayerBackend _backend;
  final ValueNotifier<PlayerEngine?> _active = ValueNotifier(null);
  bool _supported = false;

  @override
  bool get isSupported => _supported;

  @override
  ValueListenable<PlayerEngine?> get active => _active;

  @override
  void start(PlayerEngine engine) {
    if (!_supported || _backend._disposed) return;
    // Only this backend's engines reach here: the pool hands back what
    // `create` made.
    final id = (engine as _NativePlayerEngine)._id;
    if (id == null) return;
    unawaited(_backend._send(_backend._host.startPictureInPicture(id)));
  }

  @override
  void stop() {
    if (_active.value == null || _backend._disposed) return;
    unawaited(_backend._send(_backend._host.stopPictureInPicture()));
  }
}

// --- Engine -----------------------------------------------------------------

final class _NativePlayerEngine implements SoundTapEngine {
  _NativePlayerEngine(
    this._backend,
    this.key,
    this._trace, {
    required this.use,
    required this.hasEffects,
  });

  final NativePlayerBackend _backend;
  final MediaKey key;
  final PlayerEngineUse use;
  // Whether its platform player is created with an effect chain.
  final bool hasEffects;
  // The engine's id in the timeline marks (PlayerTrace).
  final String _trace;
  final ValueNotifier<PlayerState> _state = ValueNotifier(const PlayerState());

  // The platform player, once its create call answered.
  int? _id;
  Future<void> Function()? _unpublish;
  _Stream? _stream;
  String? _codec;
  bool _disposed = false;

  // The host's wishes, which the platform player follows.
  bool _playing = false;
  double _speed = 1;
  bool _looping = false;
  double _volume = 1;
  String? _outputDevice;
  PlayerSoundTap? _tap;
  VideoTone? _tone;

  // What the platform last reported.
  PlayerPhase _phase = PlayerPhase.idle;
  NativePlayerSnapshot? _last;
  Object? _error;

  // The playhead: a position at a clock time and whether it moves from there;
  // a seek not reported yet wins over both. It moves at [_rate] (media time
  // per clock time) for [_slew] after the anchor, then at [_velocity]: a
  // report that disagrees with the playhead shown is reached over a few
  // frames, never by a step (see _apply).
  Duration _anchor = Duration.zero;
  Duration _anchoredAt = Duration.zero;
  double _rate = 1;
  Duration _slew = Duration.zero;
  bool _advancing = false;
  // The rate the platform's playhead was measured to move at, where it is not
  // the speed asked for; null while it is, or nothing says otherwise.
  double? _measured;
  // A report still to be measured from: its position and its sampling time,
  // while it moves.
  ({Duration position, int at})? _sample;
  // Whether the platform's playhead was seen to move since it last started.
  bool _hasMoved = false;
  final ReportPace _pace = ReportPace();
  // Whether the last measure was off the speed asked for.
  bool _wasOff = false;
  // Whether it was seen to tell one position twice while it went on: it looks
  // where it is less often than it reports.
  bool _isCoarse = false;
  // Whether a speed was asked for that no measure showed yet.
  bool _awaitsSpeed = false;
  // Whether it stands where it was shown when it ran out of bytes.
  bool _waited = false;
  // For the watchdog: when the last report came, and when the reported
  // position last moved (or the player last started), on this clock.
  Duration _reportedAt = Duration.zero;
  Duration _movedAt = Duration.zero;
  Duration? _lastReported;

  /// The fastest rate a measurement is believed up to.
  static const double _fastestRate = 8;

  /// Two reports closer than this measure nothing: positions are told in whole
  /// milliseconds, and a report repeated a moment later, because something else
  /// changed, would read as a player that stands or races.
  static const Duration _measureOver = Duration(milliseconds: 50);

  /// From here on, a position that is the same is one that stands.
  static const Duration _standsOver = Duration(milliseconds: 3);

  /// The same for a player that looks where it is less often than it reports:
  /// a step of its position is then up to a report old, which over this much
  /// is less than [_nearSpeed].
  static const Duration _measureCoarseOver = Duration(seconds: 1);

  /// How long a player that moved may tell one position before it stands. Its
  /// playback loop may sleep for half of what its output holds, and reads
  /// nothing meanwhile; the sound goes on.
  static const Duration _sleepsUpTo = Duration(milliseconds: 400);

  /// A rate this near to the speed asked for is that speed: the rest is how
  /// the platform reads its position.
  static const double _nearSpeed = 0.15;

  // The rate the playhead moves at between reports: the measured one, or
  // the speed asked for until there is one.
  double get _velocity => _measured ?? _speed;
  Duration? _seekTarget;
  Duration? _held;
  int _seekId = 0;

  bool get _playsInBackground =>
      use.playsInBackground ?? _backend._backgroundAudio;

  @override
  ValueListenable<PlayerState> get state => _state;

  @override
  int? get soundOutput => _id == null ? null : _last?.soundOutput;

  Duration? get _duration => switch (_last?.durationUs) {
    final us? => Duration(microseconds: us),
    null => null,
  };

  // The platform reports the end a little off the duration (the last
  // sample's time, or past it): an ended pass and anything past the end
  // read as the duration.
  @override
  Duration get position {
    final target = _seekTarget;
    if (target != null) return target;
    final duration = _duration;
    if (_phase == PlayerPhase.ended && duration != null) return duration;
    if (!_advancing) {
      return duration != null && _anchor > duration ? duration : _anchor;
    }
    final moved = _movedBy(_backend._clock.elapsed);
    if (duration == null || duration <= Duration.zero || moved <= duration) {
      return moved;
    }
    return _looping
        ? Duration(microseconds: moved.inMicroseconds % duration.inMicroseconds)
        : duration;
  }

  // The unclamped playhead at clock time [now] while it advances.
  Duration _movedBy(Duration now) {
    final since = now - _anchoredAt;
    if (since <= _slew) return _anchor + since * _rate;
    return _anchor + _slew * _rate + (since - _slew) * _velocity;
  }

  // Moves the playhead to [position] at once, at the speed from now.
  void _anchorAt(Duration position) {
    _anchor = position;
    _anchoredAt = _backend._clock.elapsed;
    _rate = _velocity;
    _slew = Duration.zero;
  }

  /// A disagreement past which a report is taken at once, a jump: a seek
  /// the platform made by itself, a stall, a clock gone wrong.
  static const Duration _jumpOver = Duration(milliseconds: 500);

  /// How far from the measured rate the playhead moves at most while it makes
  /// up a disagreement: a quarter, never a burst or a stall.
  static const double _slewShare = 0.25;

  /// How long it takes to make up a small disagreement: long enough that a few
  /// milliseconds, which every report is off by, are not seen as a pace that
  /// changes ten times a second.
  static const Duration _slewOver = Duration(milliseconds: 400);

  // Takes a report of [reported] (on the course now) while the playhead
  // advances: the playhead keeps its place and moves up to a quarter faster or
  // slower than the measured rate until it is on the reported course, so a
  // platform a little behind or ahead never shows as a step, a burst or a
  // stall. A wrap, or a disagreement over [_jumpOver], is taken at once.
  void _slewTo(Duration reported, Duration shown) {
    final now = _backend._clock.elapsed;
    final speed = _velocity;
    final duration = _duration;
    final apart = reported - shown;
    final wrapped =
        _looping &&
        duration != null &&
        apart.isNegative &&
        -apart > duration ~/ 2;
    if (wrapped || apart.abs() > _jumpOver) return _anchorAt(reported);
    if (speed <= 0 || apart == Duration.zero) {
      // One that stands is waited for where the playhead is, not gone back to.
      return _anchorAt(apart.isNegative ? shown : reported);
    }
    final deviation = math.min(
      speed * _slewShare,
      apart.inMicroseconds.abs() / _slewOver.inMicroseconds,
    );
    _anchor = shown;
    _anchoredAt = now;
    _rate = apart.isNegative ? speed - deviation : speed + deviation;
    _slew = Duration(
      microseconds: (apart.inMicroseconds.abs() / deviation).round(),
    );
  }

  // The least difference seen between this clock and the platform's, in
  // microseconds: the platform's sampling time plus it is when a report
  // read with no delay would have arrived.
  int? _clockOffset;

  // Where [position], read at [at] on the platform's clock, is by [now]:
  // moved on at the measured rate for the time the report spent on its way
  // beyond the quickest one seen. Without it each report's own delay read as
  // the playhead running ahead of the player, a disagreement made up by
  // every report in turn.
  Duration _reportedNow(Duration position, int at, Duration now) {
    final seen = now.inMicroseconds - at;
    final offset = _clockOffset = switch (_clockOffset) {
      final least? when least <= seen => least,
      _ => seen,
    };
    final late = seen - offset;
    if (late <= 0) return position;
    return position + Duration(microseconds: (late * _velocity).round());
  }

  // Fails a player that reports playing but stopped: its position has not
  // moved, or no report came, for [NativePlayerBackend.stallTimeout]. A
  // platform player whose decoders went away without an error keeps saying
  // it plays; this makes that a failure the viewer shows and can retry.
  void _checkStall(Duration now) {
    if (_disposed || !_advancing || _id == null) return;
    const timeout = NativePlayerBackend.stallTimeout;
    if (now - _reportedAt > timeout) {
      _log('watchdog: no report for ${timeout.inSeconds} s');
      return _fail(
        'The platform player of $key stopped: no report for '
        '${timeout.inSeconds} s while it plays',
      );
    }
    if (now - _movedAt > timeout) {
      _log('watchdog: position stands still');
      _fail(
        'The platform player of $key stopped: it reports playing, but its '
        'position has not moved for ${timeout.inSeconds} s',
      );
    }
  }

  // Takes the rate since the report measured from, [position] read at [at] on
  // the platform's clock.
  void _measure(Duration position, int at) {
    final from = _sample;
    if (from == null) {
      _sample = (position: position, at: at);
      return;
    }
    final elapsed = at - from.at;
    final moved = position - from.position;
    if (!_hasMoved && moved <= Duration.zero) {
      // It says it plays while its sound is still starting.
      if (elapsed >= _standsOver.inMicroseconds) _measured = 0;
      return;
    }
    _hasMoved = true;
    final over = _isCoarse ? _measureCoarseOver : _measureOver;
    if (elapsed < over.inMicroseconds) return;
    _sample = (position: position, at: at);
    // A wrap measures nothing.
    if (moved.isNegative) return;
    final rate = (moved.inMicroseconds / elapsed).clamp(0.0, _fastestRate);
    final isOff = (rate - _speed).abs() > _speed * _nearSpeed;
    // One measure off the speed is a position that was corrected, which the
    // playhead makes up; the second is a player that runs at another. After a
    // change of speed the first counts: the player still runs at the old one.
    if (!isOff) {
      _measured = null;
      _awaitsSpeed = false;
    } else if (_wasOff || _awaitsSpeed) {
      _measured = rate;
    }
    _wasOff = isOff;
  }

  // Whether [reported], read at [at], only repeats the report before, by a
  // player that has not looked since: it says nothing of where the sound is.
  bool _repeats(Duration reported, int at, Duration now) {
    if (!_hasMoved || _measured == 0 || reported != _lastReported) return false;
    if (now - _movedAt >= _sleepsUpTo * (1 / math.min(1, _speed))) return false;
    final from = _sample;
    if (from != null && at - from.at >= _measureOver.inMicroseconds) {
      _isCoarse = true;
    }
    return true;
  }

  // Measures from a playhead at [position], read at [at], that starts now.
  void _measureFrom(Duration position, int at) {
    _measured = null;
    _isCoarse = false;
    _hasMoved = false;
    _wasOff = false;
    _sample = (position: position, at: at);
  }

  @override
  void prepare({Duration startAt = Duration.zero}) {
    if (_disposed || _phase != PlayerPhase.idle) return;
    _phase = PlayerPhase.preparing;
    _seekTarget ??= startAt.isNegative ? Duration.zero : startAt;
    PlayerTrace.mark('prepare', _trace);
    _emit();
    unawaited(_open());
  }

  Future<void> _open() async {
    final backend = _backend;
    try {
      final device = await backend._device;
      final sources = await backend._sourcesOf(key);
      final source = backend._choose(sources, device);
      if (_disposed) return;
      if (source == null) {
        final failed = backend._failedCodecs;
        return _fail(
          'No source of $key plays on this device'
          '${failed.isEmpty ? '' : ' (decoders that failed: ${failed.join(', ')})'}',
        );
      }
      _codec = source.codec;
      final hls = source.kind == PlayerSourceKind.hls;
      final local = source.kind == PlayerSourceKind.local;
      if (hls) {
        _stream = backend._openStream(source.request);
      } else if (!local) {
        final unpublish = await backend._publish(source.request);
        if (_disposed) return unawaited(unpublish());
        _unpublish = unpublish;
        PlayerTrace.mark('published', _trace);
      }
      final stream = _stream;
      final tone = _tone;
      final sent = NativePlayerSettings(
        startAtUs: (_seekTarget ?? _anchor).inMicroseconds,
        seekId: _seekId,
        playing: _playing,
        speed: _speed,
        looping: _looping,
        volume: _volume,
        preparedBufferMs: backend.preparedBuffer.ahead.inMilliseconds,
        preparedBufferBytes: backend.preparedBuffer.bytes,
        effects: hasEffects,
        hasPicture: use.hasPicture,
        playsInBackground: _playsInBackground,
        tapsSound: use.tapsSound,
        pitchWhenFaster: use.pitchWhenFaster,
        tone: _sentTone,
      );
      PlayerTrace.mark('create-sent', _trace);
      final id = await backend._host.create(
        NativePlayerSource(
          cacheKey: source.request.cacheKey.value,
          readerApi: backend._readerApi,
          mimeType: source.mimeType,
          playlistUrl: hls ? source.request.url.toString() : null,
          streamId: stream?.id,
          fileUrl: local ? source.request.url.toString() : null,
        ),
        sent,
      );
      // Disposed while the call was out: the publication went with the
      // engine; the platform player is all that is left.
      if (_disposed) return backend._send(backend._host.dispose(id));
      _id = id;
      PlayerTrace.mark('created', _trace, 'p$id');
      _log('created on the platform (${source.mimeType})');
      _catchUp(id, sent, tone);
      backend._register(id, this);
    } on Object catch (error) {
      if (!_disposed)
        _fail('Opening $key on the platform player failed: $error');
    }
  }

  // Sends the wishes that changed while the create call was out.
  // [tone] is the one [sent] was made from.
  void _catchUp(int id, NativePlayerSettings sent, VideoTone? tone) {
    final host = _backend._host;
    final send = _backend._send;
    if (_seekId != sent.seekId) {
      unawaited(send(host.seekTo(id, _seekTarget!.inMicroseconds, _seekId)));
    }
    if (_speed != sent.speed) unawaited(send(host.setSpeed(id, _speed)));
    if (_looping != sent.looping) {
      unawaited(send(host.setLooping(id, _looping)));
    }
    if (_volume != sent.volume) {
      unawaited(send(host.setVolume(id, _volume, 0)));
    }
    if (_outputDevice case final device?) {
      unawaited(send(host.setOutputDevice(id, device)));
    }
    if (_tap != null) _sendTap(id);
    if (!identical(_tone, tone)) unawaited(send(host.setTone(id, _sentTone)));
    if (_playing != sent.playing) {
      unawaited(send(_playing ? host.play(id) : host.pause(id)));
    }
  }

  NativeTone? get _sentTone => switch (_tone) {
    final tone? => NativeTone(values: tone.values, curves: tone.curves),
    null => null,
  };

  // The platform's name of a decoder that failed to start.
  static const String _decoderInitFailed = 'ERROR_CODE_DECODER_INIT_FAILED';

  void _apply(NativePlayerSnapshot snapshot) {
    if (_disposed) return;
    final failedCodec = snapshot.failedCodec;
    if (snapshot.phase == NativePlayerPhase.failed && failedCodec != null) {
      _backend._failedCodecs.add(failedCodec);
      if (failedCodec == _codec) return _retryAfterDecoderFailure();
    }
    final previous = _last;
    _last = snapshot;
    if (snapshot.seekId >= _seekId) {
      // A held playhead stays where it was sent until it moves: the
      // platform lands on the nearest sample, a millisecond short at the end.
      _held = _seekTarget ?? _held;
      _seekTarget = null;
    }
    final sought = _held != null;
    if (snapshot.advancing) _held = null;
    final reported = _held ?? Duration(microseconds: snapshot.positionUs);
    final phase = switch (snapshot.phase) {
      NativePlayerPhase.preparing => PlayerPhase.preparing,
      NativePlayerPhase.ready => PlayerPhase.ready,
      NativePlayerPhase.buffering => PlayerPhase.buffering,
      NativePlayerPhase.ended => PlayerPhase.ended,
      NativePlayerPhase.failed => PlayerPhase.failed,
    };
    if (phase != _phase) PlayerTrace.mark('phase', _trace, phase.name);
    if (snapshot.firstFrameRendered &&
        !(previous?.firstFrameRendered ?? false)) {
      PlayerTrace.mark('first-frame-received', _trace);
    }
    // A periodic report while it went on playing is measured and slewed to;
    // a seek, a pause and a start are taken as they are, and the rate is
    // measured again from there.
    final now = _backend._clock.elapsed;
    final sampledAt = snapshot.sampledAtUs;
    if (PlayerDiagnostics.enabled && snapshot.advancing) {
      _pace.took(reported, at: sampledAt, shown: position, tell: _log);
    }
    final wasAdvancing = _advancing && !sought && _seekTarget == null;
    final continuous = wasAdvancing && snapshot.advancing && phase == _phase;
    if (continuous && _repeats(reported, sampledAt, now)) {
      // The playhead goes on as it did.
    } else if (continuous) {
      // Where the playhead shows now, before the rate it moved at changes.
      final shown = _movedBy(now);
      final stood = _measured == 0;
      if (_hasMoved && _measured != 0 && reported == _lastReported) {
        // Told for longer than any player sleeps: it stands.
        _measured = 0;
      } else {
        _measure(reported, sampledAt);
      }
      final course = _reportedNow(reported, sampledAt, now);
      if (stood && _hasMoved && course > shown) {
        // It said it plays before it moved (the sound was starting): this is
        // its real start, taken at once like any other.
        _measureFrom(reported, sampledAt);
        _hasMoved = true;
        _anchorAt(course);
      } else {
        _slewTo(course, shown);
      }
    } else {
      final shown = position;
      final starved = wasAdvancing && phase == PlayerPhase.buffering;
      _measureFrom(reported, sampledAt);
      // It ran out of bytes a little before the playhead shown: it waits where
      // it is shown, and goes on from there.
      final waits =
          (starved || (_waited && _playing && !sought)) &&
          reported < shown &&
          shown - reported <= _jumpOver;
      _waited = waits && !snapshot.advancing;
      _anchorAt(waits ? shown : reported);
    }
    if (!snapshot.advancing) _sample = null;
    _reportedAt = now;
    if (!continuous || reported != _lastReported) _movedAt = now;
    _lastReported = reported;
    _advancing = snapshot.advancing;
    _phase = phase;
    if (_phase == PlayerPhase.failed) {
      final reason = snapshot.error ?? 'it gave no reason';
      // A decoder that would not start for a format the device handles (the
      // platform names no failed codec): no decoder was free.
      _error = failedCodec == null && reason.startsWith(_decoderInitFailed)
          ? PlayerDecoderBusy('$key: $reason')
          : 'The platform player failed playing $key: $reason';
      _log('$_error');
      _advancing = false;
      _closeNative('the platform player failed');
    }
    _emit();
    _backend._watchAdvancing();
  }

  // The decoder of the chosen source's codec failed: that codec is not
  // tried again on this device, and the next source prepares from where
  // this one was.
  void _retryAfterDecoderFailure() {
    _log('decoder ${_codec ?? '-'} failed; trying the next source');
    _openAnew('its decoder failed');
  }

  // Goes on in another platform player, from where this one was.
  void _openAnew(String reason) {
    _seekTarget ??= position;
    _advancing = false;
    _closeNative(reason);
    _phase = PlayerPhase.preparing;
    _last = null;
    _emit();
    unawaited(_open());
  }

  void _fail(Object error) {
    _log('failed: $error');
    _phase = PlayerPhase.failed;
    _error = error;
    _advancing = false;
    _closeNative('failed');
    _emit();
    _backend._watchAdvancing();
  }

  void _log(String message) =>
      PlayerDiagnostics.log('engine ${_id ?? '-'} ($key): $message');

  // Lets go of the platform player and the publication, keeping this
  // engine's state. [reason] goes to the diagnostics: a platform player that
  // went away while shown is traced to who let it go.
  void _closeNative(String reason) {
    final id = _id;
    if (id != null) _log('releasing the platform player: $reason');
    final unpublish = _unpublish;
    final stream = _stream;
    _id = null;
    _unpublish = null;
    _stream = null;
    if (id != null) _backend._unregister(id);
    unawaited(() async {
      if (id != null) await _backend._send(_backend._host.dispose(id));
      if (unpublish != null) await _backend._send(unpublish());
      if (stream != null) await _backend._send(stream.close());
    }());
  }

  void _emit() {
    if (_disposed) return;
    final last = _last;
    final holds =
        _phase == PlayerPhase.ready ||
        _phase == PlayerPhase.buffering ||
        _phase == PlayerPhase.ended;
    final failed = _phase == PlayerPhase.failed;
    final width = last?.width;
    final height = last?.height;
    final next = PlayerState(
      phase: _phase,
      playing: _playing,
      duration: _duration,
      buffered: [
        if (last != null && !failed)
          for (var i = 0; i + 1 < last.buffered.length; i += 2)
            PlayerTimeRange(
              Duration(microseconds: last.buffered[i]),
              Duration(
                microseconds: last.buffered[i + 1] < last.buffered[i]
                    ? last.buffered[i]
                    : last.buffered[i + 1],
              ),
            ),
      ],
      videoSize: width != null && height != null && !failed
          ? Size(width.toDouble(), height.toDouble())
          : null,
      quarterTurns: last?.quarterTurns ?? 0,
      textureId: holds ? last?.textureId : null,
      firstFrameRendered: holds && (last?.firstFrameRendered ?? false),
      standingAt: switch (last?.standingAtUs) {
        final us? when holds => Duration(microseconds: us),
        _ => null,
      },
      speed: _speed,
      looping: _looping,
      volume: _volume,
      error: failed ? _error : null,
    );
    if (_state.value != next) _state.value = next;
  }

  // Re-anchors the extrapolated playhead at its value now, before a change
  // to how it moves.
  void _reanchor() {
    if (_seekTarget != null) return;
    _anchorAt(position);
  }

  @override
  void play() {
    if (_disposed) return;
    _playing = true;
    _emit();
    final id = _id;
    if (id != null) unawaited(_backend._send(_backend._host.play(id)));
  }

  @override
  void pause() {
    if (_disposed) return;
    _reanchor();
    _advancing = false;
    _playing = false;
    _emit();
    final id = _id;
    if (id != null) unawaited(_backend._send(_backend._host.pause(id)));
  }

  @override
  void seekTo(Duration position) {
    if (_disposed) return;
    var target = position.isNegative ? Duration.zero : position;
    final duration = _duration;
    if (duration != null && target > duration) target = duration;
    _seekTarget = target;
    _seekId++;
    final id = _id;
    if (id != null) {
      unawaited(
        _backend._send(
          _backend._host.seekTo(id, target.inMicroseconds, _seekId),
        ),
      );
    }
  }

  @override
  void setSpeed(double speed) {
    if (_disposed) return;
    _reanchor();
    _speed = speed;
    // The new speed stands in until two reports measure the rate again: a
    // measure from before would run the playhead at the old one.
    _measured = null;
    _sample = null;
    _wasOff = false;
    _awaitsSpeed = true;
    _emit();
    final id = _id;
    if (id != null) {
      unawaited(_backend._send(_backend._host.setSpeed(id, speed)));
    }
  }

  @override
  void setLooping({required bool looping}) {
    if (_disposed) return;
    _looping = looping;
    _emit();
    final id = _id;
    if (id != null) {
      unawaited(_backend._send(_backend._host.setLooping(id, looping)));
    }
  }

  @override
  void setVolume(double volume, {Duration over = Duration.zero}) {
    if (_disposed) return;
    _volume = volume.clamp(0, 1).toDouble();
    _emit();
    final id = _id;
    if (id != null) {
      unawaited(
        _backend._send(
          _backend._host.setVolume(id, _volume, over.inMilliseconds),
        ),
      );
    }
  }

  @override
  void setOutput(SoundOutput output) {
    if (_disposed) return;
    final device = switch (output) {
      SoundOutput$Device(:final id) => id,
      _ => null,
    };
    if (device == _outputDevice) return;
    _outputDevice = device;
    final id = _id;
    if (id != null) {
      unawaited(_backend._send(_backend._host.setOutputDevice(id, device)));
    }
  }

  @override
  void tapSound(PlayerSoundTap? tap) {
    if (_disposed || !use.tapsSound) return;
    _tap = tap;
    if (_id case final id?) _sendTap(id);
  }

  void _sendTap(int id) => unawaited(
    _backend._send(
      _backend._host.setSoundTap(
        id,
        _tap?.samples ?? 0,
        _tap?.every.inMilliseconds ?? 0,
      ),
    ),
  );

  void _heard(Uint8List samples) {
    final tap = _tap;
    // One told before a pause, or before the tap was closed, comes late.
    if (_disposed || tap == null || !_playing) return;
    final bytes = ByteData.sublistView(samples);
    tap.onSound(
      Float32List.fromList([
        for (var at = 0; at + 1 < samples.length; at += 2)
          bytes.getInt16(at, Endian.little) / 32768,
      ]),
    );
  }

  @override
  void setAdjust(AdjustPart? adjust) {
    if (_disposed || !hasEffects) return;
    final tone = VideoTone.of(adjust);
    if (tone == _tone) return;
    _tone = tone;
    final id = _id;
    if (id != null) {
      unawaited(_backend._send(_backend._host.setTone(id, _sentTone)));
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _closeNative('the engine was disposed');
    _disposed = true;
    _advancing = false;
    _backend._watchAdvancing();
  }
}

// --- HLS streams ------------------------------------------------------------

/// One engine's HLS stream: the parts its platform player opened, keyed by
/// URL under the stream's key.
final class _Stream {
  _Stream(this._backend, this.id, this._request);

  final NativePlayerBackend _backend;
  final int id;
  final RangedRequest _request;
  final CancelToken _cancel = CancelToken();
  final Map<int, Future<void> Function()> _segments = {};
  bool _closed = false;

  BytesCacheKey _keyOf(String url) =>
      BytesCacheKey.within(_request.cacheKey, url);

  Future<NativeStreamPart> openPlaylist(String url) async {
    final bytes = await _backend._loadPlaylist(
      BytesRequest(
        url: url,
        headers: _request.headers,
        cacheKey: _keyOf(url),
        quota: _request.quota,
        cancelToken: _cancel,
      ),
    );
    _ensureOpen();
    // A playlist holds nothing open: its id only answers the close.
    return NativeStreamPart(partId: _backend._nextPartId++, bytes: bytes);
  }

  Future<NativeStreamPart> openSegment(String url) async {
    final key = _keyOf(url);
    final unpublish = await _backend._publish(
      RangedRequest(
        url: Uri.parse(url),
        cacheKey: key,
        headers: _request.headers,
        quota: _request.quota,
      ),
    );
    if (_closed) {
      await unpublish();
      _ensureOpen();
    }
    final partId = _backend._nextPartId++;
    _segments[partId] = unpublish;
    _backend._partStreams[partId] = this;
    return NativeStreamPart(partId: partId, cacheKey: key.value);
  }

  Future<void> closePart(int partId) async {
    await _segments.remove(partId)?.call();
  }

  /// Withdraws every segment still open and refuses new parts.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _cancel.cancel();
    _backend._streams.remove(id);
    final open = _segments.entries.toList();
    _segments.clear();
    for (final MapEntry(key: partId, value: unpublish) in open) {
      _backend._partStreams.remove(partId);
      await unpublish();
    }
  }

  void _ensureOpen() {
    if (_closed) throw StateError('Stream $id is closed');
  }
}

/// How far ahead a player that has not played yet buffers: at most [ahead]
/// of media and [bytes] of it, whichever comes first. A prepared, paused
/// player would otherwise fill its whole forward buffer (tens of seconds,
/// tens of megabytes for a large video) for an item the user may never play.
/// The cap lifts at the player's first play.
@immutable
final class PreparedBuffer {
  /// Creates a cap of [ahead] and [bytes].
  const PreparedBuffer({required this.ahead, required this.bytes})
    : assert(bytes >= 0, 'A byte cap is not negative.');

  /// About two seconds and 2 MiB: a first frame and a start that needs no
  /// wait, as a neighbour's fetch does.
  static const PreparedBuffer standard = PreparedBuffer(
    ahead: Duration(seconds: 2),
    bytes: 2 * 1024 * 1024,
  );

  /// No cap: a prepared player buffers as a playing one.
  static const PreparedBuffer none = PreparedBuffer(
    ahead: Duration.zero,
    bytes: 0,
  );

  /// The most media buffered ahead; zero for no cap.
  final Duration ahead;

  /// The most bytes buffered; zero for no cap.
  final int bytes;

  @override
  bool operator ==(Object other) =>
      other is PreparedBuffer && other.ahead == ahead && other.bytes == bytes;

  @override
  int get hashCode => Object.hash(ahead, bytes);

  @override
  String toString() => 'PreparedBuffer($ahead, $bytes bytes)';
}
