import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_capture/src/voice/pcm_capture_hand.dart';
import 'package:mpx_core/mpx_core.dart';

/// Records a voice into an Ogg/Opus file.
///
/// It stands beside the `RoundVideoRecorder` and asks for the microphone
/// alone. Unlike a round video a recording is there at once, before the
/// microphone is, so that a press that ends early can cancel it.
///
/// Implementations: `CodecVoiceRecorder` over a [PcmCaptureHand], and the fake
/// in `testing.dart`; both meet `VoiceRecorderContract`.
abstract interface class VoiceRecorder {
  /// What the user said to the microphone so far. Asks nothing.
  Future<MicrophonePermission> access();

  /// Asks for the microphone; true when it may record.
  Future<bool> requestPermission();

  /// The microphones there are.
  Future<List<MicrophoneDevice>> devices();

  /// Starts recording into [outputPath] (an existing file is replaced). On the
  /// web, where there are no files, the path is only a name: the output has an
  /// object URL.
  ///
  /// [claim] is filed with the sound arbiter, and again on each resume. With
  /// [onto] the recording goes on after the kept part of that take; its file
  /// is another one than [outputPath] and is left as it is. [opensAfter] is
  /// called once the sound is given and holds the microphone back, as until a
  /// start sound is over. [onSound] gets each block as it was heard, without
  /// the take it goes on from: after the host's processor, and before the
  /// beginning and the end are made silent and soft for the file. It is as long
  /// as the file's sound, and changes no sample.
  VoiceRecording start({
    required String outputPath,
    SoundClaim claim = const SoundClaim(SoundKind.voiceRecording),
    RecordedTake? onto,
    Future<void> Function()? opensAfter,
    void Function(Float32List samples)? onSound,
  });

  /// Writes the kept part of [take] into [outputPath], a file of its own. The
  /// sound is copied, not encoded again. Fails with a [CaptureException].
  Future<VoiceOutput> cut(RecordedTake take, {required String outputPath});

  /// Deletes a finished file. Harmless when it is gone.
  Future<void> delete(String path);
}

/// One voice being recorded.
///
/// Every control does nothing once [output] settled.
abstract interface class VoiceRecording {
  /// Completes once sound flows. Fails as [output] does when the recording
  /// does not start.
  Future<void> get started;

  /// Where it stands. It changes with each block of sound.
  ValueListenable<VoiceRecordingState> get state;

  /// The waveform so far, the one of the take recorded onto included. Computed
  /// when asked.
  AudioWaveform get waveform;

  /// The finished file, or a [CaptureException]: [CapturePermissionDenied],
  /// [CaptureRefused] when the sound arbiter does not give the microphone,
  /// [CaptureCancelled] after [cancel], else [CaptureFailed].
  Future<VoiceOutput> get output;

  /// Closes the microphone and keeps the recording open: what comes after
  /// [resume] goes on in the same file. During a [resume] it takes that back;
  /// before the recording has started it does nothing.
  Future<void> pause();

  /// Goes on after a pause of any [VoicePause]. Fails with a
  /// [CaptureException] when the microphone is not given, [CaptureCancelled]
  /// when another call took it back; the recording is then paused as before.
  Future<void> resume();

  /// Finishes the file; the same future as [output]. A recording that has not
  /// started is cancelled.
  Future<VoiceOutput> stop();

  /// Drops the recording and its file. Idempotent; completes once the
  /// microphone is free and the file is gone.
  Future<void> cancel();
}

/// Where a [VoiceRecording] stands.
enum VoiceRecordingPhase {
  /// The microphone is not open yet.
  starting,

  /// Sound flows into the file.
  recording,

  /// Nothing is recorded, and it can go on.
  paused,

  /// The file is being finished.
  finishing,

  /// The output settled.
  done,
}

/// Why a [VoiceRecording] is paused.
enum VoicePause {
  /// It was asked to.
  asked,

  /// The sound arbiter took the sound, as for a call.
  soundLost,

  /// The microphone is gone.
  deviceLost,
}

/// See [VoiceRecording.state].
@immutable
final class VoiceRecordingState {
  /// Creates a state.
  const VoiceRecordingState({
    this.phase = VoiceRecordingPhase.starting,
    this.elapsed = Duration.zero,
    this.level = 0,
    this.pause,
  });

  /// Where it stands.
  final VoiceRecordingPhase phase;

  /// How much sound was recorded, the take recorded onto included. Counted
  /// from the samples, so paused time is not in it.
  final Duration elapsed;

  /// How loud it is now, 0 to 1 on one scale on every platform; 0 while
  /// nothing is recorded.
  final double level;

  /// Why it is paused, or null while it is not.
  final VoicePause? pause;

  @override
  bool operator ==(Object other) =>
      other is VoiceRecordingState &&
      other.phase == phase &&
      other.elapsed == elapsed &&
      other.level == level &&
      other.pause == pause;

  @override
  int get hashCode => Object.hash(phase, elapsed, level, pause);

  @override
  String toString() =>
      'VoiceRecordingState(${phase.name}, $elapsed, level: $level'
      '${pause == null ? '' : ', ${pause!.name}'})';
}

/// The finished file of a voice.
@immutable
final class VoiceOutput {
  /// Describes a finished file.
  const VoiceOutput({
    required this.path,
    required this.size,
    required this.duration,
    required this.waveform,
  });

  /// The file: an absolute path, or an object URL on the web.
  final String path;

  /// Its size in bytes.
  final int size;

  /// Its playing time, from its samples.
  final Duration duration;

  /// Its waveform.
  final AudioWaveform waveform;

  @override
  bool operator ==(Object other) =>
      other is VoiceOutput &&
      other.path == path &&
      other.size == size &&
      other.duration == duration &&
      other.waveform == waveform;

  @override
  int get hashCode => Object.hash(path, size, duration, waveform);

  @override
  String toString() => 'VoiceOutput($path, $size B, $duration, $waveform)';
}
