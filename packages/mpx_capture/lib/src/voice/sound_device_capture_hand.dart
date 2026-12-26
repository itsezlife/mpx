import 'dart:async';
import 'dart:typed_data';

import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_capture/src/voice/pcm_capture_hand.dart';
import 'package:mpx_core/mpx_core.dart';

/// Voice capture on Windows and Linux: the one input of the app's
/// [SoundDeviceLayer], the layer of the arbiter's `DesktopSoundHands`.
///
/// Which microphone it is was said to the layer by the arbiter, from the same
/// settings a recorder reads: the input given to [open] changes nothing.
///
/// These systems ask no one: [access] is always granted, and a microphone the
/// user turned off in the system's settings does not open, or is silent. A Mac
/// does ask, which this hand cannot: `PlatformCaptureHand` does.
final class SoundDeviceCaptureHand implements PcmCaptureHand {
  /// Creates a hand over [layer], which stays its owner's.
  const SoundDeviceCaptureHand(SoundDeviceLayer layer) : _layer = layer;

  final SoundDeviceLayer _layer;

  @override
  Future<MicrophonePermission> access() async => MicrophonePermission.granted;

  @override
  Future<MicrophonePermission> requestAccess() => access();

  @override
  Future<List<MicrophoneDevice>> devices() async => [
    for (final device in await _layer.devices(SoundDeviceKind.input))
      MicrophoneDevice(
        id: device.id,
        name: device.name,
        isDefault: device.isDefault,
      ),
  ];

  @override
  Future<PcmFeed> open({SoundInput input = const SoundInput.system()}) async {
    final recording = await _layer.record();
    if (recording == null) throw const CaptureFailed('no microphone opens');
    return _Feed(recording);
  }
}

final class _Feed implements PcmFeed {
  _Feed(this._recording) {
    _recording.blocks.listen(
      _blocks.add,
      onDone: () {
        if (!_isClosed) {
          _blocks.addError(
            const CaptureFailed(
              'the microphone is gone',
              code: CaptureFailed.deviceLost,
            ),
          );
        }
        unawaited(_blocks.close());
      },
    );
  }

  final SoundRecording _recording;
  final StreamController<Float32List> _blocks = StreamController();
  bool _isClosed = false;

  @override
  Stream<Float32List> get blocks => _blocks.stream;

  @override
  Future<void> close() {
    _isClosed = true;
    return _recording.stop();
  }
}
