import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/record/take_source.dart';
import 'package:mpx_capture/src/voice/voice_recorder.dart';
import 'package:mpx_core/mpx_core.dart';

/// A [VoiceRecording] as a [TakeSource].
final class VoiceTakeSource implements TakeSource {
  /// Creates the source of a recording that was just started.
  VoiceTakeSource(this._recording);

  final VoiceRecording _recording;

  VoiceRecordingState get _state => _recording.state.value;

  @override
  Future<void> get started => _recording.started;

  @override
  Listenable get changes => _recording.state;

  @override
  TakeStand get stand => switch (_state) {
    VoiceRecordingState(phase: VoiceRecordingPhase.recording) =>
      TakeStand.recording,
    VoiceRecordingState(
      phase: VoiceRecordingPhase.paused,
      pause: VoicePause.soundLost || VoicePause.deviceLost,
    ) =>
      TakeStand.stopped,
    VoiceRecordingState(phase: VoiceRecordingPhase.done) => TakeStand.lost,
    VoiceRecordingState() => TakeStand.still,
  };

  @override
  Duration get elapsed => _state.elapsed;

  @override
  double get level => _state.level;

  @override
  List<int> get waveform => _recording.waveform.peaks;

  @override
  RecordPicture? get picture => null;

  @override
  RecordCamera? get camera => null;

  @override
  void switchCamera() {}

  @override
  void setFlash({required bool on}) {}

  @override
  void zoom(double scale) {}

  @override
  void endZoom() {}

  @override
  Future<void> pause() => _recording.pause();

  @override
  Future<void> resume() => _recording.resume();

  @override
  Future<RecordedTake> stop() async => takeOf(await _recording.stop());

  @override
  Future<void> cancel() => _recording.cancel();

  @override
  Future<void> get freed => _recording.output.then<void>(
    (_) {},
    // The microphone of one that failed is free once its cancel is through.
    onError: (Object _) => _recording.cancel(),
  );

  /// The take in [output].
  static RecordedTake takeOf(VoiceOutput output, {bool viewOnce = false}) =>
      RecordedTake(
        path: output.path,
        kind: RecordKind.voice,
        duration: output.duration,
        waveform: output.waveform.peaks,
        viewOnce: viewOnce,
      );
}
