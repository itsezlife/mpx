import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// The page's lock on the screen, where the browser gives one.
final class WebScreenLock$JS {
  bool _isOn = false;
  bool _isAsking = false;
  web.WakeLockSentinel? _lock;

  // The browser takes it back as the page is hidden, and does not return it.
  late final JSFunction _seen = ((web.Event _) => unawaited(_take())).toJS;

  /// Whether the screen is to stay on.
  void set({required bool isOn}) {
    if (isOn == _isOn) return;
    _isOn = isOn;
    if (isOn) {
      web.document.addEventListener('visibilitychange', _seen);
      unawaited(_take());
    } else {
      web.document.removeEventListener('visibilitychange', _seen);
      _lock?.release().toDart.ignore();
      _lock = null;
    }
  }

  Future<void> _take() async {
    final navigator = web.window.navigator;
    if (_isAsking || !_isOn || !navigator.has('wakeLock')) return;
    if (web.document.visibilityState != 'visible') return;
    _isAsking = true;
    try {
      final lock = await navigator.wakeLock.request('screen').toDart;
      if (_isOn) {
        _lock = lock;
      } else {
        lock.release().toDart.ignore();
      }
    } on Object {
      // The browser gives none now, with the page out of sight or little
      // battery left. What plays goes on.
    }
    _isAsking = false;
  }
}
