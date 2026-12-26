import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';
import 'package:web/web.dart' as web;

/// The page's media session from the browser's side.
///
/// A page can read its texts and its state back. The handlers and the position
/// it cannot, so what it hands the browser is kept on the way there; the browser
/// still gets it, and refuses what it does not take.
final class PageSession {
  PageSession._(this._prototype)
    : _setHandler = _prototype[_handler]! as JSFunction,
      _setPosition = _prototype[_position]! as JSFunction;

  /// Listens in until the test is over.
  factory PageSession.open() {
    final type = globalContext['MediaSession']! as JSObject;
    final session = PageSession._(type['prototype']! as JSObject).._listen();
    addTearDown(session._close);
    return session;
  }

  static const String _handler = 'setActionHandler';
  static const String _position = 'setPositionState';

  final JSObject _prototype;
  final JSFunction _setHandler;
  final JSFunction _setPosition;

  /// The actions with a handler.
  final Map<String, JSFunction> handlers = {};

  /// The position given last, and how often one was.
  web.MediaPositionState? position;
  int positions = 0;

  /// The actions this browser is to know nothing of.
  final Set<String> unknown = {};

  static web.MediaSession get session => web.window.navigator.mediaSession;

  /// Has a browser without media sessions, until the test is over.
  static void remove() {
    final object = globalContext['Object']! as JSObject;
    final navigator = globalContext['Navigator']! as JSObject;
    final prototype = navigator['prototype']! as JSObject;
    final name = 'mediaSession'.toJS;
    final own = object.callMethod<JSAny?>(
      'getOwnPropertyDescriptor'.toJS,
      prototype,
      name,
    );
    prototype.delete(name);
    addTearDown(
      () => object.callMethod<JSAny?>(
        'defineProperty'.toJS,
        prototype,
        name,
        own,
      ),
    );
  }

  void _listen() {
    _prototype[_handler] =
        ((JSObject self, JSString action, JSFunction? handler) {
          final name = action.toDart;
          _setHandler.callAsFunction(
            self,
            unknown.contains(name) ? 'no such action'.toJS : action,
            handler,
          );
          handler == null ? handlers.remove(name) : handlers[name] = handler;
        }).toJSCaptureThis;
    _prototype[_position] = ((JSObject self, [JSObject? state]) {
      state == null
          ? _setPosition.callAsFunction(self)
          : _setPosition.callAsFunction(self, state);
      position = state as web.MediaPositionState?;
      positions++;
    }).toJSCaptureThis;
  }

  void _close() {
    _prototype[_handler] = _setHandler;
    _prototype[_position] = _setPosition;
  }

  /// Has the browser call the page as for its user's press. Nothing without a
  /// handler.
  void act(String action, {double? seekTime, double? seekOffset}) {
    final details = JSObject()..['action'] = action.toJS;
    if (seekTime != null) details['seekTime'] = seekTime.toJS;
    if (seekOffset != null) details['seekOffset'] = seekOffset.toJS;
    handlers[action]?.callAsFunction(null, details);
  }

  /// Presses the button of [command], where the browser has such a button.
  void press(NowPlayingCommand command) => switch (command) {
    NowPlayingCommand$Play() => act('play'),
    NowPlayingCommand$Pause() => act('pause'),
    NowPlayingCommand$Stop() => act('stop'),
    NowPlayingCommand$Previous() => act('previoustrack'),
    NowPlayingCommand$Next() => act('nexttrack'),
    NowPlayingCommand$SeekTo(:final position) => act(
      'seekto',
      seekTime: _seconds(position),
    ),
    NowPlayingCommand$Skip(:final amount) => act(
      amount.isNegative ? 'seekbackward' : 'seekforward',
      seekOffset: _seconds(amount.abs()),
    ),
    _ => null,
  };

  static double _seconds(Duration time) => time.inMilliseconds / 1000;

  static const Map<NowPlayingControl, Set<String>> _actions = {
    NowPlayingControl.playPause: {'play', 'pause'},
    NowPlayingControl.stop: {'stop'},
    NowPlayingControl.previous: {'previoustrack'},
    NowPlayingControl.next: {'nexttrack'},
    NowPlayingControl.seek: {'seekto'},
    NowPlayingControl.skip: {'seekbackward', 'seekforward'},
  };

  /// What the browser has of the page; null for nothing.
  NowPlayingReading? read() {
    final metadata = session.metadata;
    final state = session.playbackState;
    if (metadata == null) {
      expect(state, 'none');
      expect(handlers, isEmpty);
      expect(position, isNull);
      return null;
    }
    final at = position;
    return NowPlayingReading(
      title: metadata.title,
      performer: metadata.artist,
      isPlaying: state == 'playing',
      controls: {
        for (final MapEntry(key: control, value: actions) in _actions.entries)
          if (actions.every(handlers.containsKey)) control,
      },
      duration: at == null ? null : _duration(at.duration),
      position: at == null ? null : _duration(at.position),
      // The browser stands still with a paused page, whatever the rate.
      rate: state == 'playing' ? at?.playbackRate : 0,
    );
  }

  static Duration _duration(double seconds) =>
      Duration(milliseconds: (seconds * 1000).round());
}

/// The page's locks on the screen. The browser of a test may have none to give,
/// so these are the test's own.
final class PageLocks {
  PageLocks._();

  /// Answers for the browser until the test is over.
  factory PageLocks.open() {
    final locks = PageLocks._();
    final type = globalContext['WakeLock']! as JSObject;
    final prototype = type['prototype']! as JSObject;
    final request = prototype['request'];
    addTearDown(() => prototype['request'] = request);
    prototype['request'] = locks._request.toJS;
    return locks;
  }

  final List<JSObject> _given = [];

  /// Whether the browser gives none, as with little battery left.
  bool refuses = false;

  /// How many are held.
  int get held => _given.length;

  JSPromise<JSObject> _request(JSString type) {
    expect(type.toDart, 'screen');
    if (refuses) return Future<JSObject>.error('no lock').toJS;
    final lock = JSObject();
    lock['release'] = (() {
      _given.remove(lock);
      return Future<JSAny?>.value().toJS;
    }).toJS;
    _given.add(lock);
    return Future.value(lock).toJS;
  }

  /// The browser takes them all, as it does when the page is hidden, and says
  /// so when it is seen again.
  void hideAndShow() {
    _given.clear();
    web.document.dispatchEvent(web.Event('visibilitychange'));
  }
}

/// Another tab of the app, as far as [channel] knows.
final class PageTab {
  PageTab._(String channel) : _channel = web.BroadcastChannel(channel) {
    _channel.onmessage = ((web.MessageEvent event) {
      heard.add('${event.data.dartify()}');
    }).toJS;
  }

  /// Opens it until the test is over.
  factory PageTab.open(String channel) {
    final tab = PageTab._(channel);
    addTearDown(tab._close);
    return tab;
  }

  final web.BroadcastChannel _channel;

  void _close() => _channel.close();

  /// What it was told, oldest first.
  final List<String> heard = [];

  /// Tells the page [message].
  void say(String message) => _channel.postMessage(message.toJS);
}
