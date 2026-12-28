import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:mpx_player/src/now_playing/now_playing_command.dart';
import 'package:mpx_player/src/now_playing/now_playing_details.dart';
import 'package:mpx_player/src/now_playing/now_playing_state.dart';
import 'package:mpx_player/src/now_playing/now_playing_surface.dart';
import 'package:mpx_player/src/now_playing/web/web_now_playing_surface.dart';
import 'package:mpx_player/src/now_playing/web/web_screen_lock_js.dart';
import 'package:web/web.dart' as web;

/// The surface of this page.
WebNowPlayingSurface? $webNowPlayingSurface() =>
    web.window.navigator.has('mediaSession') ? WebNowPlayingSurface$JS() : null;

/// The [WebNowPlayingSurface] over the page's media session.
final class WebNowPlayingSurface$JS implements WebNowPlayingSurface {
  /// Takes the page's session over, and empties it: a page that restarted
  /// without a reload left its last there.
  WebNowPlayingSurface$JS() {
    _current?._screen.set(isOn: false);
    _current = this;
    _session.metadata = null;
    _clear();
  }

  // Whose the page's one session is.
  static WebNowPlayingSurface$JS? _current;

  final web.MediaSession _session = web.window.navigator.mediaSession;

  // The browser's actions of each control.
  static const Map<NowPlayingControl, List<String>> _actions = {
    NowPlayingControl.playPause: ['play', 'pause'],
    NowPlayingControl.stop: ['stop'],
    NowPlayingControl.previous: ['previoustrack'],
    NowPlayingControl.next: ['nexttrack'],
    NowPlayingControl.seek: ['seekto'],
    NowPlayingControl.skip: ['seekbackward', 'seekforward'],
  };

  @override
  late final Set<NowPlayingControl> controls = {
    for (final MapEntry(key: control, value: actions) in _actions.entries)
      if (actions.every(_isKnown)) control,
  };

  // A browser refuses the actions it does not have; there is no other way to
  // ask.
  bool _isKnown(String action) {
    try {
      _session.setActionHandler(action, null);
      return true;
    } on Object {
      return false;
    }
  }

  NowPlayingCommandHandler? _onCommand;
  Duration _skipBy = Duration.zero;
  final WebScreenLock$JS _screen = WebScreenLock$JS();
  NowPlayingDetails? _details;
  NowPlayingCover? _cover;
  // Where the browser finds a cover in memory.
  String? _blob;
  late final JSFunction _handler = _heard.toJS;

  @override
  void attach(NowPlayingCommandHandler onCommand) => _onCommand = onCommand;

  void _heard(_ActionDetails details) {
    final command = switch (details.action) {
      'play' => const NowPlayingCommand.play(),
      'pause' => const NowPlayingCommand.pause(),
      'stop' => const NowPlayingCommand.stop(),
      'previoustrack' => const NowPlayingCommand.previous(),
      'nexttrack' => const NowPlayingCommand.next(),
      'seekto' => NowPlayingCommand.seekTo(_ofSeconds(details.seekTime!)),
      'seekbackward' => NowPlayingCommand.skip(-_amountOf(details)),
      'seekforward' => NowPlayingCommand.skip(_amountOf(details)),
      _ => null,
    };
    if (command != null) _onCommand?.call(command);
  }

  // The browser may leave the amount to the page.
  Duration _amountOf(_ActionDetails details) => switch (details.seekOffset) {
    null => _skipBy,
    final seconds => _ofSeconds(seconds),
  };

  // An action without a handler is one the browser does not offer.
  void _offer(Set<NowPlayingControl> offered) {
    for (final control in controls) {
      for (final action in _actions[control]!) {
        _session.setActionHandler(
          action,
          offered.contains(control) ? _handler : null,
        );
      }
    }
  }

  @override
  void show(NowPlayingState state) {
    if (!identical(_current, this)) return;
    _screen.set(isOn: state.wakes.contains(NowPlayingWake.screen));
    switch (state) {
      case NowPlayingState$Hidden():
        _showDetails(null);
        _clear();
      case NowPlayingState$Shown(:final details, :final status):
        _showDetails(details);
        _session.playbackState = status == NowPlayingStatus.playing
            ? 'playing'
            : 'paused';
        _showPosition(state);
        _offer(state.controls);
        _skipBy = state.skipBy;
    }
  }

  void _clear() {
    _session
      ..playbackState = 'none'
      ..setPositionState();
    _offer(const {});
  }

  // Only when they are others: a browser fetches the picture of each anew.
  void _showDetails(NowPlayingDetails? details) {
    if (details == _details) return;
    _details = details;
    final before = _blob;
    if (details?.cover != _cover) {
      _cover = details?.cover;
      _blob = _blobOf(_cover);
    }
    _session.metadata = details == null
        ? null
        : web.MediaMetadata(
            web.MediaMetadataInit(
              title: details.title,
              artist: details.performer ?? '',
              album: details.album ?? '',
              artwork: [?_imageOf(details.cover)].toJS,
            ),
          );
    if (before != null && before != _blob) web.URL.revokeObjectURL(before);
  }

  static String? _blobOf(NowPlayingCover? cover) => switch (cover) {
    NowPlayingCover$Bytes(:final bytes, :final mimeType) =>
      web.URL.createObjectURL(
        web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType)),
      ),
    _ => null,
  };

  web.MediaImage? _imageOf(NowPlayingCover? cover) => switch (cover) {
    NowPlayingCover$Bytes(:final mimeType) => web.MediaImage(
      src: _blob!,
      type: mimeType,
    ),
    NowPlayingCover$Uri(:final uri) => web.MediaImage(src: '$uri'),
    // A page reads no files.
    NowPlayingCover$File() || null => null,
  };

  // The speed and not the rate: the browser takes no 0, and stands still by the
  // state.
  void _showPosition(NowPlayingState$Shown state) {
    final duration = state.duration;
    if (duration == null) return _session.setPositionState();
    _session.setPositionState(
      web.MediaPositionState(
        duration: _toSeconds(duration),
        playbackRate: state.speed,
        // It refuses one past the end.
        position: _toSeconds(
          state.position > duration ? duration : state.position,
        ),
      ),
    );
  }

  static Duration _ofSeconds(double seconds) => Duration(
    microseconds: (seconds * Duration.microsecondsPerSecond).round(),
  );

  static double _toSeconds(Duration time) =>
      time.inMicroseconds / Duration.microsecondsPerSecond;

  @override
  void dispose() {
    show(const NowPlayingState.hidden());
    if (identical(_current, this)) _current = null;
    // Of one that lost the session before.
    _screen.set(isOn: false);
    if (_blob case final blob?) web.URL.revokeObjectURL(blob);
    _blob = null;
    _onCommand = null;
  }
}

/// What the browser says of a press.
extension type _ActionDetails._(JSObject _) implements JSObject {
  external String get action;
  external double? get seekTime;
  external double? get seekOffset;
}
