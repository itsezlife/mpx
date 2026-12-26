import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/backend/player_backend.dart';
import 'package:mpx_player/src/player/player_state.dart';
import 'package:mpx_player/src/source/player_source.dart';
import 'package:mpx_player/src/web/web_media_loader_js.dart';
import 'package:mpx_player/src/web/web_picture_js.dart';
import 'package:web/web.dart' as web;

/// One media element of the page, and the engine that has it.
final class WebPlayerElement$JS {
  /// Puts an element of [tag] into the page, out of sight.
  WebPlayerElement$JS(this.tag) {
    media = _make();
    if (media.isA<web.HTMLVideoElement>()) {
      _picture = WebPicture$JS(id, media as web.HTMLVideoElement);
    }
  }

  /// `audio` or `video`.
  final String tag;

  /// What a view finds its picture by (`PlayerState.textureId`).
  final int id = ++_count;
  static int _count = 0;

  /// The browser's element.
  late web.HTMLMediaElement media;
  WebPicture$JS? _picture;

  WebPlayerEngine$JS? _holder;
  final Set<WebPlayerEngine$JS> _waiting = {};

  static const List<String> _events = [
    'loadedmetadata',
    'loadeddata',
    'durationchange',
    'progress',
    'canplay',
    'playing',
    'waiting',
    'pause',
    'seeked',
    'ended',
    'error',
  ];

  late final JSFunction _listener = ((web.Event event) {
    _holder?._heard(event.type);
    _letIn();
  }).toJS;

  web.HTMLMediaElement _make() {
    final media = web.document.createElement(tag) as web.HTMLMediaElement
      ..preload = 'auto'
      // In the page, since some browsers decode nothing outside it.
      ..style.cssText =
          'position:fixed;left:0;top:0;width:1px;height:1px;opacity:0;'
          'pointer-events:none;visibility:hidden'
      ..setAttribute('aria-hidden', 'true')
      ..setAttribute('playsinline', '');
    for (final type in _events) {
      media.addEventListener(type, _listener);
    }
    web.document.body!.append(media);
    return media;
  }

  /// Gives it to [engine] at once. The one that had it stands.
  void take(WebPlayerEngine$JS engine) {
    if (identical(_holder, engine)) return;
    _waiting.remove(engine);
    _holder?._leave();
    _holder = engine;
    _empty();
  }

  /// Gives it to [engine] once nobody plays on it or is opened by it.
  void wait(WebPlayerEngine$JS engine) {
    _waiting.add(engine);
    _letIn();
  }

  /// [engine] needs it no more.
  void release(WebPlayerEngine$JS engine) {
    _waiting.remove(engine);
    if (!identical(_holder, engine)) return;
    _holder = null;
    _empty();
    _letIn();
  }

  void _letIn() {
    if (_waiting.isEmpty || (_holder?._isBusy ?? false)) return;
    final next = _waiting.first;
    take(next);
    next._bind();
  }

  // Loading nothing ends what was loaded, with every event still to come of it.
  // Within a touch it also has the browser let this element sound from then on.
  void _empty() {
    media
      ..pause()
      ..removeAttribute('src')
      ..load();
    _picture?.clear();
  }

  // Has it load [url]. With [isRead] the page may read the file, if its server
  // agrees; the load fails if not.
  void _load(String url, {required bool isRead}) {
    if (_gain != null && !isRead) _renew();
    _isReadable = false;
    if (isRead) {
      media.crossOrigin = 'anonymous';
    } else {
      media.removeAttribute('crossorigin');
    }
    media.src = url;
  }

  // The sound of the one there leads through the page for good. A browser that
  // lets an element sound for a touch of its own may refuse the new one.
  void _renew() {
    _gain?.disconnect();
    _gain = null;
    media.remove();
    media = _make();
  }

  // --- Above its own volume ---

  web.AudioContext? _context;
  web.GainNode? _gain;
  double _wanted = 1;
  bool _isWaking = false;

  /// Whether the page may read what is loaded: only then can its sound be led
  /// through the page. Any other would be silent there.
  bool _isReadable = false;

  /// Plays at [level] of the file's own loudness, which may be above 1.
  void setLevel(double level) {
    media.volume = math.min(level, 1);
    _wanted = math.max(level, 1);
    if (_gain case final gain?) {
      gain.gain.value = _wanted;
    } else if (_wanted > 1) {
      unawaited(_amplify());
    }
  }

  // Once the element's sound goes through the page it does so for good, and is
  // heard only while the context runs: so not before that does.
  Future<void> _amplify() async {
    if (_isWaking || !_isReadable) return;
    _isWaking = true;
    final context = _context ??= web.AudioContext();
    await _wake(context);
    _isWaking = false;
    if (_gain != null || _wanted == 1 || !_isReadable) return;
    if (_isDisposed || context.state != 'running') return;
    _gain = context.createGain()
      ..gain.value = _wanted
      ..connect(context.destination);
    context.createMediaElementSource(media).connect(_gain!);
  }

  // It answers once the browser lets the page sound, however long that takes.
  static Future<void> _wake(web.AudioContext context) async {
    if (context.state == 'running') return;
    try {
      await context.resume().toDart;
    } on Object {
      // It was closed.
    }
  }

  /// Starts it. What the browser answers.
  JSPromise<JSAny?> play() {
    if (_gain != null) unawaited(_wake(_context!));
    return media.play();
  }

  bool _isDisposed = false;

  /// Takes it out of the page. Idempotent.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _holder = null;
    _waiting.clear();
    _empty();
    _picture?.dispose();
    _context?.close().toDart.ignore();
    media.remove();
  }
}

/// A [PlayerEngine] on a [WebPlayerElement$JS] it shares with others.
final class WebPlayerEngine$JS implements PlayerEngine {
  /// Creates an engine for [key], idle.
  WebPlayerEngine$JS({
    required WebPlayerElement$JS element,
    required this.key,
    required this.use,
    required int output,
    required PlayerSourcesOf sourcesOf,
    required WebMediaLoader$JS loader,
    required void Function(WebPlayerEngine$JS engine) onDispose,
  }) : _element = element,
       _output = output,
       _sourcesOf = sourcesOf,
       _loader = loader,
       _onDispose = onDispose;

  /// The media it plays.
  final MediaKey key;

  /// What it was made for.
  final PlayerEngineUse use;

  final WebPlayerElement$JS _element;
  final int _output;
  final PlayerSourcesOf _sourcesOf;
  final WebMediaLoader$JS _loader;
  final void Function(WebPlayerEngine$JS engine) _onDispose;
  final ValueNotifier<PlayerState> _state = ValueNotifier(const PlayerState());

  // What the element is to load, once it is known.
  String? _url;
  // What was fetched for it alone.
  String? _own;
  final CancelToken _cancel = CancelToken();
  // Whether the element has it, and whether it knows what it is.
  bool _isBound = false;
  bool _isOpen = false;
  // Whether its server does not let the page read it.
  bool _isUnreadable = false;
  bool _isDisposed = false;

  // The host's wishes.
  bool _playing = false;
  bool _isRefused = false;
  double _speed = 1;
  bool _looping = false;
  double _volume = 1;

  PlayerPhase _phase = PlayerPhase.idle;
  Object? _error;
  Duration? _duration;
  List<PlayerTimeRange> _buffered = const [];
  Size? _size;
  bool _hasFrame = false;

  // The playhead is the element's while it moves there, and this otherwise.
  Duration _at = Duration.zero;
  bool _isMoving = false;

  // Which start of the element the browser answers.
  int _start = 0;

  // The volume it is at, on its way to [_volume].
  double _level = 1;
  Timer? _way;

  web.HTMLMediaElement get _media => _element.media;

  bool get _holds => identical(_element._holder, this);

  /// Whether another engine has to wait for the element.
  bool get _isBusy => _playing || (_isBound && !_isOpen);

  @override
  ValueListenable<PlayerState> get state => _state;

  @override
  int? get soundOutput =>
      _phase == PlayerPhase.idle || _isDisposed ? null : _output;

  @override
  Duration get position => _isMoving && _holds ? _clamp(_shown) : _at;

  Duration get _shown => _ofSeconds(_media.currentTime);

  static Duration _ofSeconds(num seconds) => Duration(
    microseconds: (seconds * Duration.microsecondsPerSecond).round(),
  );

  static double _toSeconds(Duration time) =>
      time.inMicroseconds / Duration.microsecondsPerSecond;

  Duration _clamp(Duration at) {
    if (at.isNegative) return Duration.zero;
    final duration = _duration;
    return duration != null && at > duration ? duration : at;
  }

  // --- Its source ---

  @override
  void prepare({Duration startAt = Duration.zero}) {
    if (_isDisposed || _phase != PlayerPhase.idle) return;
    _phase = PlayerPhase.preparing;
    if (_at == Duration.zero) _at = _clamp(startAt);
    _emit();
    // Not a moment later than it must be: a browser may let the page sound
    // only while it handles a touch.
    try {
      switch (_sourcesOf(key)) {
        case final Future<List<PlayerSource>> sources:
          sources.then(_choose).catchError(_fail).ignore();
        case final List<PlayerSource> sources:
          _choose(sources);
      }
    } on Object catch (error) {
      _fail(error);
    }
  }

  void _choose(List<PlayerSource> sources) {
    if (_isDisposed) return;
    final source = _loader.choose(sources);
    if (source == null) return _fail('No source of $key plays in this browser');
    if (_loader.directUrlOf(source) case final url?) return _found(url);
    _loader
        .fetch(source, cancel: _cancel)
        .then((url) {
          if (_isDisposed) return _loader.release(url);
          _found(_own = url);
        })
        .catchError(_fail)
        .ignore();
  }

  void _found(String url) {
    _url = url;
    if (_holds) {
      _bind();
    } else {
      _element.wait(this);
    }
  }

  // Gives the element what it is to load and how it is to play it.
  void _bind() {
    final url = _url;
    if (url == null || _isBound || !_holds) return;
    _isBound = true;
    _isOpen = false;
    _level = _volume;
    _element._load(url, isRead: _isRead(url));
    _media
      ..loop = _looping
      ..defaultPlaybackRate = _speed
      ..playbackRate = _speed
      ..currentTime = _toSeconds(_at);
    _element.setLevel(_level);
    if (_playing) _sound();
  }

  // Whether the page is to read the file itself: for a picture, or where its
  // sound goes through the page or may have to.
  bool _isRead(String url) =>
      _isOfThisPage(url) ||
      use.hasPicture ||
      !_isUnreadable && (use.loudest > 1 || _element._gain != null);

  static bool _isOfThisPage(String url) =>
      web.URL(url, web.document.baseURI).origin == web.window.location.origin;

  // Its server may only have refused the page the reading of it.
  bool _loadsUnread() {
    final url = _url;
    if (_isUnreadable || _isOpen || url == null || use.hasPicture) return false;
    if (_isOfThisPage(url) || !_isRead(url)) return false;
    _isUnreadable = true;
    _isBound = false;
    _bind();
    return true;
  }

  // Another engine takes the element.
  void _leave() {
    _stand();
    _playing = false;
    _way?.cancel();
    _way = null;
    if (_phase == PlayerPhase.buffering) _phase = PlayerPhase.ready;
    _isBound = false;
    _isOpen = false;
    _hasFrame = false;
    // It is still to be opened, or was only told to play.
    if (_phase == PlayerPhase.preparing && _url != null) {
      scheduleMicrotask(() {
        if (!_isDisposed && !_holds) _element.wait(this);
      });
    }
    _emit();
  }

  // --- What the element tells ---

  void _heard(String type) {
    if (!_isBound) return;
    switch (type) {
      case 'error':
        if (_loadsUnread()) return;
        final error = _media.error;
        return _fail(
          'The browser cannot play $key: ${error?.code} ${error?.message}',
        );
      case 'loadedmetadata':
        _isOpen = true;
        // It could be read, if it was to be.
        _element
          .._isReadable = _isRead(_url!)
          ..setLevel(_level);
        _duration = _length;
        _size = _pictureSize;
        _at = _clamp(_at);
        // Where it was sent before it knew the media, if the browser did not.
        if ((_shown - _at).abs() > const Duration(milliseconds: 20)) {
          _media.currentTime = _toSeconds(_at);
        }
      case 'durationchange':
        _duration = _length;
      case 'playing' || 'seeked':
        // The browser's own doing, as a pause may be.
        if (type == 'playing' && !_media.paused) _playing = true;
        if (_playing && !_media.paused && !_media.seeking) _isMoving = true;
      case 'pause':
        // The browser's own doing: a key, or its page of players.
        if (_playing && _media.paused && !_media.ended) {
          _stand();
          _playing = false;
        }
    }
    _look();
  }

  Size? get _pictureSize {
    if (!use.hasPicture) return null;
    final video = _media as web.HTMLVideoElement;
    if (video.videoWidth == 0 || video.videoHeight == 0) return null;
    return Size(video.videoWidth.toDouble(), video.videoHeight.toDouble());
  }

  Duration? get _length =>
      _media.duration.isFinite ? _ofSeconds(_media.duration) : null;

  // Reads the phase off the element.
  void _look() {
    if (_isBound && _isOpen) {
      _hasFrame |=
          _size != null &&
          _media.readyState >= web.HTMLMediaElement.HAVE_CURRENT_DATA;
      final ranges = _media.buffered;
      _buffered = [
        for (var i = 0; i < ranges.length; i++)
          PlayerTimeRange(
            _ofSeconds(ranges.start(i)),
            _ofSeconds(ranges.end(i)),
          ),
      ];
      if (_media.ended) {
        _stand();
        _at = _duration ?? _at;
        _phase = PlayerPhase.ended;
      } else {
        final waits =
            _playing &&
            _media.readyState < web.HTMLMediaElement.HAVE_FUTURE_DATA;
        _phase = waits ? PlayerPhase.buffering : PlayerPhase.ready;
      }
    }
    _emit();
  }

  void _fail(Object error) {
    if (_isDisposed || _phase == PlayerPhase.failed) return;
    _stand();
    _phase = PlayerPhase.failed;
    _error = error;
    _element.release(this);
    _isBound = false;
    _isOpen = false;
    _emit();
  }

  // The playhead rests where it is.
  void _stand() {
    _at = position;
    _isMoving = false;
    _start++;
  }

  void _emit() {
    if (_isDisposed) return;
    final failed = _phase == PlayerPhase.failed;
    final next = PlayerState(
      phase: _phase,
      playing: _playing,
      isRefused: _isRefused,
      duration: _duration,
      buffered: failed ? const [] : _buffered,
      videoSize: failed ? null : _size,
      // Another one's picture is not its own.
      textureId: _isOpen && _size != null && !failed ? _element.id : null,
      firstFrameRendered: _hasFrame && !failed,
      speed: _speed,
      looping: _looping,
      volume: _volume,
      error: failed ? _error : null,
    );
    if (_state.value != next) _state.value = next;
  }

  // --- Commands ---

  @override
  void play() {
    if (_isDisposed) return;
    _playing = true;
    _isRefused = false;
    if (_phase != PlayerPhase.idle && _phase != PlayerPhase.failed) {
      if (!_holds) {
        if (_phase == PlayerPhase.ended) _at = Duration.zero;
        if (_phase != PlayerPhase.preparing) _phase = PlayerPhase.buffering;
        _element.take(this);
        _bind();
      } else if (_isBound) {
        _sound();
      }
    }
    _emit();
  }

  void _sound() {
    if (_media.ended) {
      _at = Duration.zero;
      _phase = PlayerPhase.ready;
    }
    final start = ++_start;
    void refused(JSObject error) {
      final name = error['name'];
      if (start != _start || _isDisposed || !name.isA<JSString>()) return;
      // Anything else is told by an event of the element, or is no failure:
      // a pause that came before the start.
      if ((name! as JSString).toDart != 'NotAllowedError') return;
      _stand();
      _playing = false;
      _isRefused = true;
      _look();
      _element._letIn();
    }

    (_element.play() as JSObject).callMethod<JSAny?>(
      'catch'.toJS,
      refused.toJS,
    );
  }

  @override
  void pause() {
    if (_isDisposed) return;
    _stand();
    _playing = false;
    if (_holds) {
      _media.pause();
      _look();
      _element._letIn();
    } else {
      _emit();
    }
  }

  @override
  void seekTo(Duration position) {
    if (_isDisposed) return;
    _isMoving = false;
    _at = _clamp(position);
    if (!_isBound || !_isOpen) return;
    _media.currentTime = _toSeconds(_at);
    // A pass that had ended goes on from there.
    if (_playing && _media.paused) _sound();
    _look();
  }

  @override
  void setSpeed(double speed) {
    if (_isDisposed) return;
    _speed = speed;
    if (_isBound) {
      _media
        ..defaultPlaybackRate = speed
        ..playbackRate = speed;
    }
    _emit();
  }

  @override
  void setLooping({required bool looping}) {
    if (_isDisposed) return;
    _looping = looping;
    if (_isBound) _media.loop = looping;
    _emit();
  }

  /// How often a volume on its way takes a step.
  static const Duration _step = Duration(milliseconds: 10);

  // The browser has no way of its own for an element's volume.
  @override
  void setVolume(double volume, {Duration over = Duration.zero}) {
    if (_isDisposed) return;
    _volume = volume.clamp(0, use.loudest).toDouble();
    _way?.cancel();
    _way = null;
    if (!_isBound || over <= Duration.zero) {
      _setLevel(_volume);
    } else {
      final from = _level;
      final clock = Stopwatch()..start();
      _way = Timer.periodic(_step, (timer) {
        final share = clock.elapsedMicroseconds / over.inMicroseconds;
        if (share >= 1) timer.cancel();
        _setLevel(share >= 1 ? _volume : from + (_volume - from) * share);
      });
    }
    _emit();
  }

  void _setLevel(double level) {
    _level = level;
    if (_isBound) _element.setLevel(level);
  }

  @override
  void setOutput(SoundOutput output) {}

  @override
  void setAdjust(AdjustPart? adjust) {}

  @override
  void dispose() {
    if (_isDisposed) return;
    _stand();
    _isDisposed = true;
    _playing = false;
    _way?.cancel();
    _element.release(this);
    _cancel.cancel();
    if (_own case final url?) _loader.release(url);
    _onDispose(this);
  }
}
