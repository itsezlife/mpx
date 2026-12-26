import 'dart:js_interop';

import 'package:mpx_core/src/sound/web/sound_tabs.dart';

/// The tabs of this origin that opened [channel].
SoundTabs? $soundTabs(String channel) => SoundTabs$JS(channel);

/// The tabs over a `BroadcastChannel`: it reaches every tab, window and frame
/// of the origin that opened the same name, and never the sender.
final class SoundTabs$JS implements SoundTabs {
  /// Opens [channel].
  SoundTabs$JS(String channel) : _channel = _BroadcastChannel(channel);

  static const String _started = 'started';

  final _BroadcastChannel _channel;
  bool _isClosed = false;

  @override
  void tellStart() {
    if (!_isClosed) _channel.postMessage(_started.toJS);
  }

  @override
  set onStart(void Function()? listener) {
    _channel.onmessage = listener == null
        ? null
        : (_MessageEvent event) {
            final data = event.data;
            if (data.isA<JSString>() &&
                (data! as JSString).toDart == _started) {
              listener();
            }
          }.toJS;
  }

  @override
  bool get allowsStart => _navigator.getAutoplayPolicy == null
      ? _navigator.userActivation?.hasBeenActive ?? true
      : _navigator.policyOf('mediaelement') == 'allowed';

  @override
  void close() {
    if (_isClosed) return;
    _isClosed = true;
    _channel
      ..onmessage = null
      ..close();
  }
}

@JS('BroadcastChannel')
extension type _BroadcastChannel._(JSObject _) implements JSObject {
  external _BroadcastChannel(String name);
  external set onmessage(JSFunction? listener);
  external void postMessage(JSAny? message);
  external void close();
}

extension type _MessageEvent._(JSObject _) implements JSObject {
  external JSAny? get data;
}

@JS('navigator')
external _Navigator get _navigator;

extension type _Navigator._(JSObject _) implements JSObject {
  external _UserActivation? get userActivation;

  /// The browser's own answer, where it gives one.
  external JSFunction? get getAutoplayPolicy;

  @JS('getAutoplayPolicy')
  external String policyOf(String type);
}

extension type _UserActivation._(JSObject _) implements JSObject {
  external bool get hasBeenActive;
}
