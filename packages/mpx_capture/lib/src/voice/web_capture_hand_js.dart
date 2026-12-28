import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;

import 'package:mpx_capture/src/diagnostics/record_op.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_capture/src/voice/pcm_capture_hand.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:web/web.dart' as web;

/// The microphone of this page.
PcmCaptureHand? $createWebCaptureHand({Uri? worklet}) =>
    WebCaptureHand$JS(worklet);

/// A [PcmCaptureHand] over `getUserMedia` and an audio worklet.
final class WebCaptureHand$JS implements PcmCaptureHand {
  /// Creates a hand with the worklet from [_worklet], the package's asset for
  /// null.
  WebCaptureHand$JS(this._worklet);

  static const String _asset =
      'packages/mpx_capture/assets/mpx_capture_worklet.js';

  final Uri? _worklet;

  /// Whether this page was given the microphone. A browser may say afterwards
  /// that it would ask, and does not.
  bool _wasGiven = false;

  /// Null in a page that may not record: one not served securely.
  web.MediaDevices? get _media =>
      (web.window.navigator as JSObject)['mediaDevices'] as web.MediaDevices?;

  @override
  Future<MicrophonePermission> access() async {
    if (_media == null) return MicrophonePermission.denied;
    final said = await _said();
    return switch (said) {
      'granted' => MicrophonePermission.granted,
      'denied' => MicrophonePermission.denied,
      _ when _wasGiven => MicrophonePermission.granted,
      _ => MicrophonePermission.undecided,
    };
  }

  /// What the browser says; null for one that tells only when it is asked.
  static Future<String?> _said() async {
    try {
      final status = await web.window.navigator.permissions
          .query({'name': 'microphone'}.jsify()! as JSObject)
          .toDart;
      return status.state;
    } on Object {
      return null;
    }
  }

  @override
  Future<MicrophonePermission> requestAccess() async {
    final before = await access();
    if (before != MicrophonePermission.undecided) return before;
    try {
      _stop(await _ask());
      return MicrophonePermission.granted;
    } on CapturePermissionDenied {
      // A prompt that was only closed may come again.
      return await access();
    } on CaptureFailed {
      return MicrophonePermission.undecided;
    }
  }

  @override
  Future<List<MicrophoneDevice>> devices() async {
    final media = _media;
    if (media == null) return const [];
    final all = (await media.enumerateDevices().toDart).toDart;
    // Without access they come without an id, and cannot be chosen.
    final inputs = [
      for (final device in all)
        if (device.kind == 'audioinput' && device.deviceId.isNotEmpty) device,
    ];
    // Some browsers list the default one once more under this id; in the
    // others it is the first.
    final hasDefault = inputs.any((device) => device.deviceId == _default);
    return [
      for (final (i, device) in inputs.indexed)
        MicrophoneDevice(
          id: device.deviceId,
          name: device.label,
          isDefault: hasDefault ? device.deviceId == _default : i == 0,
        ),
    ];
  }

  static const String _default = 'default';

  Future<web.MediaStream> _ask([String? device]) async {
    final media = _media;
    if (media == null) {
      throw const CapturePermissionDenied('the page is not a secure one');
    }
    try {
      final stream = await media
          .getUserMedia(
            {
                  'audio': {
                    'channelCount': 1,
                    // One that is gone gives way to the default one.
                    'deviceId': ?(device == null ? null : {'ideal': device}),
                  },
                }.jsify()!
                as web.MediaStreamConstraints,
          )
          .toDart;
      _wasGiven = true;
      return stream;
    } on Object catch (error) {
      throw switch (_nameOf(error)) {
        'NotAllowedError' ||
        'SecurityError' => CapturePermissionDenied('$error'),
        _ => CaptureFailed('$error'),
      };
    }
  }

  static String? _nameOf(Object error) {
    try {
      return ((error as JSObject)['name'] as JSString?)?.toDart;
    } on Object {
      return null;
    }
  }

  static void _stop(web.MediaStream stream) {
    for (final track in stream.getTracks().toDart) {
      track.stop();
    }
  }

  @override
  Future<PcmFeed> open({SoundInput input = const SoundInput.system()}) async {
    switch (await access()) {
      case MicrophonePermission.granted:
        break;
      case MicrophonePermission.denied || MicrophonePermission.undecided:
        throw const CapturePermissionDenied('no access to the microphone');
    }
    final stream = await _ask(switch (input) {
      SoundInput$Device(:final id) => id,
      SoundInput$Headset() || SoundInput$System() => null,
    });
    final worklet = Uri.parse(web.document.baseURI).resolveUri(
      _worklet ?? Uri.parse(ui_web.assetManager.getAssetUrl(_asset)),
    );
    final feed = _Feed(stream);
    try {
      await feed.open('$worklet');
      return feed;
    } on Object catch (error) {
      await feed.close();
      throw error is CaptureException ? error : CaptureFailed('$error');
    }
  }
}

final class _Feed implements PcmFeed {
  _Feed(this._stream);

  static const String _processor = 'mpx-capture';

  /// How long a browser may take to give the first sound.
  static const Duration _patience = Duration(seconds: 5);

  final web.MediaStream _stream;
  final StreamController<Float32List> _blocks = StreamController();
  final Completer<void> _flows = Completer<void>();

  /// The worklet gave all it had.
  final Completer<void> _said = Completer<void>();
  web.AudioContext? _context;
  web.AudioWorkletNode? _node;
  Future<void>? _closing;

  @override
  Stream<Float32List> get blocks => _blocks.stream;

  Future<void> open(String worklet) async {
    for (final track in _stream.getAudioTracks().toDart) {
      track.addEventListener('ended', ((web.Event _) => _lose()).toJS);
    }
    final source = _connect();
    final context = _context!;
    await context.audioWorklet.addModule(worklet).toDart;
    final node = _node = web.AudioWorkletNode(
      context,
      _processor,
      web.AudioWorkletNodeOptions(
        numberOfInputs: 1,
        numberOfOutputs: 1,
        channelCount: 1,
        channelCountMode: 'explicit',
      ),
    );
    node.port.onmessage = ((web.MessageEvent event) {
      switch (event.data) {
        case null:
          if (!_said.isCompleted) _said.complete();
        case final block:
          _onBlock((block as JSFloat32Array).toDart);
      }
    }).toJS;
    source.connect(node);
    // Some browsers run only what leads to the output. It stays silent.
    node.connect(context.destination);
    unawaited(context.resume().toDart.then((_) {}, onError: (Object _) {}));
    await _flows.future.timeout(
      _patience,
      onTimeout: () =>
          throw const CaptureFailed('the microphone gives nothing'),
    );
    // Taken by a call, or by a page that was put to sleep.
    context.addEventListener(
      'statechange',
      ((web.Event _) {
        if (context.state != 'running') _lose();
      }).toJS,
    );
  }

  /// The device in a context of the rate that is asked for, or, where a
  /// browser joins no two rates, in one of the device's own. The worklet then
  /// makes up for the difference.
  web.AudioNode _connect() {
    final context = _context = web.AudioContext(
      web.AudioContextOptions(sampleRate: OggOpusCodec.sampleRate),
    );
    try {
      return context.createMediaStreamSource(_stream);
    } on Object {
      unawaited(_end(context));
      return (_context = web.AudioContext()).createMediaStreamSource(_stream);
    }
  }

  void _onBlock(Float32List block) {
    if (_blocks.isClosed) return;
    _blocks.add(block);
    if (!_flows.isCompleted) _flows.complete();
  }

  void _lose() {
    if (_closing != null) return;
    if (!_flows.isCompleted) {
      return _flows.completeError(
        const CaptureFailed('the microphone is gone'),
      );
    }
    _blocks.addError(
      const CaptureFailed(
        'the microphone is gone',
        code: CaptureFailed.deviceLost,
      ),
    );
    unawaited(_blocks.close());
    _closing = _letGo();
  }

  @override
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    // What was heard and not told yet. A context that sleeps does not answer.
    if (_node case final node? when _flows.isCompleted) {
      node.port.postMessage(null);
      await _said.future.timeout(
        const Duration(milliseconds: 200),
        onTimeout: () {},
      );
    }
    unawaited(_blocks.close());
    await _letGo();
  }

  Future<void> _letGo() async {
    _node?.disconnect();
    WebCaptureHand$JS._stop(_stream);
    final context = _context;
    if (context != null) await _end(context);
  }

  // The track is stopped by then, so the microphone is off all the same.
  static Future<void> _end(web.AudioContext context) async {
    if (context.state == 'closed') return;
    try {
      await context.close().toDart;
    } on Object catch (error, stackTrace) {
      MpxDiagnostics.current.emit(
        MpxEventLevel.warning,
        RecordOp.microphoneNotFreed,
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}
