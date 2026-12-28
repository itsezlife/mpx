import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_cues/src/sample/decoded/sample_output.dart';
import 'package:mpx_cues/src/sample/sample_hands.dart';
import 'package:mpx_cues/src/sample/sample_player.dart';

/// The output of this page.
SampleOutput<Object>? $openWebSampleOutput({bool Function()? mayStart}) =>
    WebSampleOutput$JS(mayStart: mayStart);

/// Samples over the Web Audio API: a decoded buffer each, all on one
/// `AudioContext`.
///
/// The context is made no sooner than the page may sound: a browser writes a
/// warning for one made before. Files are decoded without it, so they are
/// ready at the first touch.
final class WebSampleOutput$JS implements SampleOutput<JSObject> {
  /// Creates the output and waits for the first touch.
  WebSampleOutput$JS({bool Function()? mayStart}) {
    _mayStart = mayStart ?? _wasTouched;
    _listen();
  }

  /// What a browser counts as a touch of the page. The start of one by a
  /// finger does not.
  static const List<String> _touches = [
    'mousedown',
    'pointerup',
    'touchend',
    'keydown',
  ];

  /// How late a sample may start while the context wakes. Beyond, silence is
  /// better.
  static const Duration _patience = Duration(milliseconds: 300);

  /// Long enough for no click, too short to be heard as a fade.
  static const double _stopFade = 0.005;

  late final bool Function() _mayStart;
  late final JSFunction _onTouch = _touched.toJS;
  final Set<_WebVoice> _voices = {};
  _AudioContext? _context;
  bool _isListening = false;
  bool _hadTouch = false;
  bool _isDisposed = false;

  bool _wasTouched() => _navigator.userActivation?.hasBeenActive ?? _hadTouch;

  void _listen() {
    if (_isListening) return;
    _isListening = true;
    for (final type in _touches) {
      _addEventListener(type, _onTouch, true);
    }
  }

  void _unlisten() {
    if (!_isListening) return;
    _isListening = false;
    for (final type in _touches) {
      _removeEventListener(type, _onTouch, true);
    }
  }

  // Some browsers wake a context only from inside such an event.
  void _touched(JSAny? event) {
    _hadTouch = true;
    if (_mayStart()) unawaited(_wake());
  }

  /// Opens the context if need be. Whether it runs in time.
  Future<bool> _wake() async {
    final context = _context ??= _AudioContext()..onstatechange = _onState.toJS;
    if (context.state == _running) return true;
    try {
      await context.resume().toDart.timeout(_patience);
    } on Object {
      // Refused, closed meanwhile or too late: the state says it all.
    }
    return context.state == _running;
  }

  static const String _running = 'running';

  void _onState() {
    if (_isDisposed) return;
    if (_context?.state == _running) return _unlisten();
    // The browser took the sound, as for a call. No voice would ever end.
    for (final voice in [..._voices]) {
      voice.cut();
    }
    _listen();
  }

  @override
  Future<JSObject?> decode(Uint8List file) async {
    try {
      final decoder = _OfflineAudioContext(1, 1, SoundDeviceLayer.sampleRate);
      // The browser takes the buffer away from its owner.
      final bytes = Uint8List.fromList(file).buffer.toJS;
      return await decoder.decodeAudioData(bytes).toDart;
    } on Object {
      return null;
    }
  }

  @override
  SampleVoice play(
    JSObject sample, {
    required double volume,
    SampleUse use = SampleUse.feedback,
  }) {
    if (_isDisposed || !_mayStart()) return const SampleVoice.silent();
    final voice = _WebVoice(_voices.remove);
    _voices.add(voice);
    final buffer = _AudioBuffer._(sample);
    if (_context case final context? when context.state == _running) {
      voice.start(context, buffer, volume);
    } else {
      unawaited(
        _wake().then((runs) {
          if (runs && !_isDisposed) {
            voice.start(_context!, buffer, volume);
          } else {
            voice.cut();
          }
        }),
      );
    }
    return voice;
  }

  @override
  void release(JSObject sample) {}

  @override
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    _unlisten();
    for (final voice in [..._voices]) {
      voice.cut();
    }
    if (_context case final context?) {
      context.onstatechange = null;
      await context.close().toDart;
    }
  }
}

final class _WebVoice implements SampleVoice {
  _WebVoice(this._onOver);

  final void Function(_WebVoice voice) _onOver;
  final Completer<bool> _ended = Completer();
  _AudioContext? _context;
  _Source? _source;
  _Gain? _gain;
  bool _isStopping = false;

  @override
  Future<bool> get ended => _ended.future;

  void start(_AudioContext context, _AudioBuffer buffer, double volume) {
    if (_ended.isCompleted) return;
    final gain = context.createGain()..connect(context.destination);
    gain.gain.value = volume;
    _context = context;
    _gain = gain;
    _source = context.createBufferSource()
      ..buffer = buffer
      ..onended = cut.toJS
      ..connect(gain)
      ..start();
  }

  @override
  void stop() {
    final context = _context;
    if (context == null) return cut();
    if (_ended.isCompleted || _isStopping) return;
    _isStopping = true;
    final now = context.currentTime;
    final end = now + WebSampleOutput$JS._stopFade;
    final gain = _gain!.gain;
    gain
      ..setValueAtTime(gain.value, now)
      ..linearRampToValueAtTime(0, end);
    _source!.stop(end);
  }

  /// It is over, by itself or without a fade.
  void cut() {
    if (_ended.isCompleted) return;
    if (_source case final source?) {
      source
        ..onended = null
        ..stop()
        ..disconnect();
      _gain!.disconnect();
    }
    _ended.complete(_source != null);
    _onOver(this);
  }
}

@JS('addEventListener')
external void _addEventListener(
  String type,
  JSFunction listener,
  bool isCapturing,
);

@JS('removeEventListener')
external void _removeEventListener(
  String type,
  JSFunction listener,
  bool isCapturing,
);

@JS('navigator')
external _Navigator get _navigator;

extension type _Navigator._(JSObject _) implements JSObject {
  external _UserActivation? get userActivation;
}

extension type _UserActivation._(JSObject _) implements JSObject {
  external bool get hasBeenActive;
}

@JS('AudioContext')
extension type _AudioContext._(JSObject _) implements JSObject {
  external _AudioContext();
  external String get state;
  external double get currentTime;
  external _Node get destination;
  external set onstatechange(JSFunction? listener);
  external JSPromise<JSAny?> resume();
  external JSPromise<JSAny?> close();
  external _Source createBufferSource();
  external _Gain createGain();
}

@JS('OfflineAudioContext')
extension type _OfflineAudioContext._(JSObject _) implements JSObject {
  external _OfflineAudioContext(int channels, int length, int sampleRate);
  external JSPromise<_AudioBuffer> decodeAudioData(JSArrayBuffer file);
}

extension type _AudioBuffer._(JSObject _) implements JSObject {}

extension type _Node._(JSObject _) implements JSObject {
  external void connect(_Node to);
  external void disconnect();
}

extension type _Gain._(JSObject _) implements _Node {
  external _Param get gain;
}

extension type _Param._(JSObject _) implements JSObject {
  external double get value;
  external set value(double value);
  external void setValueAtTime(double value, double time);
  external void linearRampToValueAtTime(double value, double time);
}

extension type _Source._(JSObject _) implements _Node {
  external set buffer(_AudioBuffer? buffer);
  external set onended(JSFunction? listener);
  external void start();
  external void stop([double time]);
}
