import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_capture/src/platform/capture_channel.dart';
import 'package:mpx_capture/src/voice/pcm_capture_hand.dart';
import 'package:mpx_core/mpx_core.dart';

/// What Android tunes the microphone for.
enum AndroidMicrophoneSource {
  /// The system's default one.
  standard,

  /// A voice close to the phone, as little changed as the device allows.
  recognition,

  /// A call: with the device's echo canceller and gain control, where it has
  /// them.
  communication,

  /// The microphone on the side of the camera.
  camcorder,

  /// The sound as it is; the standard one where the device has none.
  unprocessed,
}

/// Voice capture on Android, iOS and macOS, through the package's native side.
///
/// It reads the microphone and sets nothing of the app's sound: the claim of
/// whoever records comes first, since on iOS no microphone opens before the
/// sound arbiter has set the app's session.
///
/// Which microphone it is:
///
/// | | System | Headset | Device |
/// | --- | --- | --- | --- |
/// | Android | the system's | the one the arbiter routed to, else the system's | that one |
/// | iOS | the session's, which the arbiter set from the same settings | same | same |
/// | macOS | the system's | the system's | that one |
///
/// A microphone that was recording and goes away is a lost device, also where
/// the system would go on with another one.
final class PlatformCaptureHand implements PcmCaptureHand {
  /// Creates a hand.
  ///
  /// [answersWithin] is how long a microphone may take to open; it then fails.
  /// One that takes longer to close is left to the system.
  ///
  /// With [isSilent] it opens no microphone and gives silence in the time of a
  /// real one, for a test where the user is not to be asked. A device named to
  /// it is watched like a real one.
  const PlatformCaptureHand({
    AndroidMicrophoneSource source = AndroidMicrophoneSource.standard,
    Duration answersWithin = const Duration(seconds: 3),
    bool isSilent = false,
  }) : _source = source,
       _answersWithin = answersWithin,
       _isSilent = isSilent;

  /// The hand with its defaults, or null where the package reads no microphone
  /// natively.
  static PcmCaptureHand? create() => switch (defaultTargetPlatform) {
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.macOS when !kIsWeb => const PlatformCaptureHand(),
    _ => null,
  };

  final AndroidMicrophoneSource _source;
  final Duration _answersWithin;
  final bool _isSilent;

  static CaptureChannel get _channel => CaptureChannel.instance;

  @override
  Future<MicrophonePermission> access() => _access(request: false);

  @override
  Future<MicrophonePermission> requestAccess() => _access(request: true);

  Future<MicrophonePermission> _access({required bool request}) async {
    if (_isSilent) return MicrophonePermission.granted;
    return switch (await _channel.invoke<String>('voiceAccess', {
      'request': request,
    })) {
      'granted' => MicrophonePermission.granted,
      'denied' => MicrophonePermission.denied,
      _ => MicrophonePermission.undecided,
    };
  }

  @override
  Future<List<MicrophoneDevice>> devices() async => [
    for (final device
        in await _channel.invoke<List<Object?>>('voiceDevices') ?? const [])
      if (device case {
        'id': final String id,
        'name': final String name,
        'isDefault': final bool isDefault,
      })
        MicrophoneDevice(id: id, name: name, isDefault: isDefault),
  ];

  @override
  Future<PcmFeed> open({SoundInput input = const SoundInput.system()}) async {
    final feed = _Feed(_channel, _answersWithin);
    try {
      await _channel
          .invoke<void>('voiceOpen', {
            'id': feed._id,
            'device': switch (input) {
              SoundInput$Device(:final id) => id,
              SoundInput$System() || SoundInput$Headset() => null,
            },
            'headset': input is SoundInput$Headset,
            'source': _source.name,
            'silent': _isSilent,
          })
          .timeout(
            _answersWithin,
            onTimeout: () =>
                throw const CaptureFailed('the microphone does not open'),
          );
    } on CaptureException {
      // One that opens after all is closed then.
      unawaited(feed.close());
      rethrow;
    }
    return feed;
  }
}

final class _Feed implements PcmFeed {
  _Feed(this._channel, this._answersWithin) : _id = _channel.nextJobId() {
    // Before the microphone opens: its first sound comes with the answer.
    _channel.listen(_id, _onEvent);
  }

  final CaptureChannel _channel;
  final Duration _answersWithin;
  final int _id;
  final StreamController<Float32List> _blocks = StreamController();
  Future<void>? _closing;

  @override
  Stream<Float32List> get blocks => _blocks.stream;

  void _onEvent(Map<Object?, Object?> event) {
    switch (event) {
      case {'type': 'sound', 'samples': final Float32List samples}:
        _blocks.add(samples);
      // A broken event stream too: nothing is heard any more.
      default:
        _blocks.addError(
          const CaptureFailed(
            'the microphone is gone',
            code: CaptureFailed.deviceLost,
          ),
        );
        _end();
    }
  }

  void _end() {
    _channel.unlisten(_id);
    unawaited(_blocks.close());
  }

  @override
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    try {
      await _channel
          .invoke<void>('voiceClose', {'id': _id})
          .timeout(_answersWithin, onTimeout: () {});
    } on CaptureException {
      // There is no microphone to close.
    }
    if (!_blocks.isClosed) _end();
  }
}
