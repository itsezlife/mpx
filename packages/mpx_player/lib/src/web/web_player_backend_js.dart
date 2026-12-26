import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/audio/video_sound.dart';
import 'package:mpx_player/src/backend/picture_in_picture.dart';
import 'package:mpx_player/src/backend/player_backend.dart';
import 'package:mpx_player/src/frames/player_frame_reader.dart';
import 'package:mpx_player/src/source/player_source.dart';
import 'package:mpx_player/src/web/web_media_loader_js.dart';
import 'package:mpx_player/src/web/web_player_backend.dart';
import 'package:mpx_player/src/web/web_player_engine_js.dart';

/// The backend of this page.
WebPlayerBackend? $webPlayerBackend({
  required PlayerSourcesOf sourcesOf,
  IBytesResolver? bytes,
  OggOpusCodec? codec,
}) => WebPlayerBackend$JS(
  sourcesOf: sourcesOf,
  bytes: bytes ?? BytesResolver.shared(),
  codec: codec,
);

/// What the browser's own element says.
bool get $hasOpus => WebMediaLoader.plays('audio/ogg; codecs=opus');

/// The [WebPlayerBackend] over the elements of a page.
final class WebPlayerBackend$JS implements WebPlayerBackend {
  /// Creates the backend; its elements are made as they are first needed.
  WebPlayerBackend$JS({
    required PlayerSourcesOf sourcesOf,
    required IBytesResolver bytes,
    OggOpusCodec? codec,
  }) : _sourcesOf = sourcesOf,
       _loader = WebMediaLoader(bytes),
       _decoder = WebMediaLoader.decoding(bytes, codec) {
    _lifecycle = AppLifecycleListener(onHide: _hidden);
  }

  final PlayerSourcesOf _sourcesOf;
  final WebMediaLoader _loader;
  final WebMediaLoader _decoder;
  WebPlayerElement? _sound;
  WebPlayerElement? _picture;
  final Set<WebPlayerEngine> _engines = {};
  PolicySoundArbiter? _arbiter;
  int _nextOutput = 1;
  bool _isDisposed = false;
  late final AppLifecycleListener _lifecycle;

  // A page plays on when it is hidden, but for what is not to.
  void _hidden() {
    for (final engine in [..._engines]) {
      final goesOn = engine.use.playsInBackground ?? true;
      if (!goesOn && engine.state.value.playing) engine.pause();
    }
  }

  @override
  PlayerEngine create(
    MediaKey key, {
    bool withEffects = false,
    PlayerEngineUse use = const PlayerEngineUse(),
  }) => _create(key, use, _loader);

  PlayerEngine _create(
    MediaKey key,
    PlayerEngineUse use,
    WebMediaLoader loader,
  ) {
    final engine = WebPlayerEngine(
      element: use.hasPicture
          ? _picture ??= WebPlayerElement('video')
          : _sound ??= WebPlayerElement('audio'),
      key: key,
      use: use,
      output: _nextOutput++,
      sourcesOf: _sourcesOf,
      loader: loader,
      onDispose: _engines.remove,
    );
    _engines.add(engine);
    if (_isDisposed) {
      engine.dispose();
      _sound?.dispose();
      _picture?.dispose();
    }
    return engine;
  }

  @override
  late final PlayerBackend decoded = _Decoded(this);

  @override
  AdjustSupport get effects => AdjustSupport.none;

  @override
  PlayerFrameReader openFrames(MediaKey key) => _NoFrames();

  @override
  SoundArbiter get arbiter => _arbiter ??= VideoSound.arbiter();

  @override
  final PictureInPicture pictureInPicture = NoPictureInPicture();

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _lifecycle.dispose();
    for (final engine in [..._engines]) {
      engine.dispose();
    }
    _sound?.dispose();
    _picture?.dispose();
    _arbiter?.dispose().ignore();
  }
}

/// The same page for files that are decoded first.
final class _Decoded implements PlayerBackend {
  _Decoded(this._page);

  final WebPlayerBackend$JS _page;

  @override
  PlayerEngine create(
    MediaKey key, {
    bool withEffects = false,
    PlayerEngineUse use = const PlayerEngineUse(),
  }) => _page._create(key, use, _page._decoder);

  @override
  AdjustSupport get effects => _page.effects;

  @override
  PlayerFrameReader openFrames(MediaKey key) => _page.openFrames(key);

  @override
  SoundArbiter get arbiter => _page.arbiter;

  @override
  PictureInPicture get pictureInPicture => _page.pictureInPicture;
}

/// No frame is read beside a player here.
final class _NoFrames implements PlayerFrameReader {
  @override
  Future<VideoFrame?> frameAt(
    Duration position, {
    int? maxSide,
    VideoFramePrecision precision = VideoFramePrecision.exact,
    CancellationToken? cancellation,
  }) => Future.error(const VideoFrameFailed(VideoFrameFailed.unreadable));

  @override
  void release() {}
}
