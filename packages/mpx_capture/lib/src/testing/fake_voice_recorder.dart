import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_capture/src/voice/pcm_capture_hand.dart';
import 'package:mpx_capture/src/voice/voice_recorder.dart';
import 'package:mpx_core/mpx_core.dart';

/// A [VoiceRecorder] without a microphone, a codec, an arbiter or a file.
///
/// A recording starts on the next turn, or when a test says so with
/// [FakeVoiceRecording.open] while [startsByItself] is off. A test records
/// with [FakeVoiceRecording.record] and takes the sound away with
/// [FakeVoiceRecording.interrupt].
final class FakeVoiceRecorder implements VoiceRecorder {
  /// Creates a recorder.
  FakeVoiceRecorder({
    this.permission = MicrophonePermission.granted,
    this.answer = MicrophonePermission.granted,
    this.startsByItself = true,
  });

  /// What the user said so far.
  MicrophonePermission permission;

  /// What the user says when asked.
  MicrophonePermission answer;

  /// Whether a recording, and a resume, get their microphone by themselves.
  bool startsByItself;

  /// Completes when the user answers; null for at once.
  Future<void>? answersAfter;

  /// The error the next start or resume fails with; used up by it.
  CaptureException? failNext;

  /// The error the next stop fails with; used up by it.
  CaptureException? failNextStop;

  /// The error the next cut fails with; used up by it.
  CaptureException? failNextCut;

  /// How often the user was asked.
  int asked = 0;

  /// Every recording started, oldest first.
  final List<FakeVoiceRecording> recordings = [];

  /// The latest recording.
  FakeVoiceRecording get last => recordings.last;

  /// The paths of the finished files there are.
  final Set<String> files = {};

  @override
  Future<MicrophonePermission> access() async => permission;

  @override
  Future<bool> requestPermission() async {
    if (permission == MicrophonePermission.undecided) {
      asked++;
      await answersAfter;
      permission = answer;
    }
    return permission == MicrophonePermission.granted;
  }

  @override
  Future<List<MicrophoneDevice>> devices() async => const [
    MicrophoneDevice(id: 'built-in', name: 'Built-in', isDefault: true),
  ];

  @override
  FakeVoiceRecording start({
    required String outputPath,
    SoundClaim claim = const SoundClaim(SoundKind.voiceRecording),
    RecordedTake? onto,
    Future<void> Function()? opensAfter,
    void Function(Float32List samples)? onSound,
  }) {
    final recording = FakeVoiceRecording._(
      this,
      outputPath,
      claim,
      onto,
      onSound,
    );
    recordings.add(recording);
    unawaited(recording._begin(opensAfter));
    return recording;
  }

  @override
  Future<VoiceOutput> cut(
    RecordedTake take, {
    required String outputPath,
  }) async {
    if (failNextCut case final error?) {
      failNextCut = null;
      throw error;
    }
    files.add(outputPath);
    return VoiceOutput(
      path: outputPath,
      size: take.keptDuration.inMilliseconds * 4,
      duration: take.keptDuration,
      waveform: AudioWaveform(take.waveform),
    );
  }

  @override
  Future<void> delete(String path) async => files.remove(path);
}

/// A recording of a [FakeVoiceRecorder], driven by the test.
final class FakeVoiceRecording implements VoiceRecording {
  FakeVoiceRecording._(
    this._owner,
    this.outputPath,
    this.claim,
    this.onto,
    this._onSound,
  ) {
    _started.future.ignore();
    _output.future.ignore();
    _recorded = onto?.keptDuration ?? Duration.zero;
    _state.value = VoiceRecordingState(elapsed: _recorded);
  }

  final FakeVoiceRecorder _owner;
  final void Function(Float32List samples)? _onSound;

  /// The path it was started with.
  final String outputPath;

  /// The claim it was started with.
  final SoundClaim claim;

  /// The take it goes on after.
  final RecordedTake? onto;

  final Completer<void> _started = Completer<void>();
  final Completer<VoiceOutput> _output = Completer<VoiceOutput>();
  final ValueNotifier<VoiceRecordingState> _state =
      ValueNotifier<VoiceRecordingState>(const VoiceRecordingState());
  Duration _recorded = Duration.zero;
  Completer<void>? _opening;

  VoiceRecordingPhase get _phase => _state.value.phase;

  @override
  Future<void> get started => _started.future;

  @override
  ValueListenable<VoiceRecordingState> get state => _state;

  @override
  Future<VoiceOutput> get output => _output.future;

  @override
  AudioWaveform get waveform => AudioWaveform(
    List.filled(AudioWaveform.standardLength, _recorded.inMilliseconds ~/ 100),
  );

  Future<void> _begin(Future<void> Function()? opensAfter) async {
    try {
      await Future<void>.value();
      await opensAfter?.call();
      if (_owner.permission != MicrophonePermission.granted) {
        throw const CapturePermissionDenied('no access to the microphone');
      }
      await _open();
      if (_phase != VoiceRecordingPhase.starting) return;
      _emit(VoiceRecordingPhase.recording);
      _started.complete();
    } on CaptureException catch (error) {
      _fail(error);
    }
  }

  Future<void> _open() async {
    if (_owner.failNext case final error?) {
      _owner.failNext = null;
      throw error;
    }
    if (_owner.startsByItself) return Future<void>.value();
    return (_opening = Completer<void>()).future;
  }

  /// Gives the microphone a start or a resume waits for.
  void open() => _endOpening();

  void _endOpening([CaptureException? error]) {
    final opening = _opening;
    _opening = null;
    if (opening == null) return;
    error == null ? opening.complete() : opening.completeError(error);
  }

  /// Records [time] of sound as loud as [level].
  void record(Duration time, {double level = 0.5}) {
    if (_phase != VoiceRecordingPhase.recording) return;
    _recorded += time;
    _onSound?.call(
      Float32List.fromList(
        List.filled(
          time.inMicroseconds * OggOpusCodec.sampleRate ~/ 1000000,
          level,
        ),
      ),
    );
    _emit(VoiceRecordingPhase.recording, level: level);
  }

  /// Pauses it for [cause], as a verdict or a lost device does.
  void interrupt([VoicePause cause = VoicePause.soundLost]) {
    if (_phase != VoiceRecordingPhase.recording) return;
    _emit(VoiceRecordingPhase.paused, pause: cause);
  }

  @override
  Future<void> pause() async {
    _endOpening(
      _phase == VoiceRecordingPhase.paused ? const CaptureCancelled() : null,
    );
    interrupt(VoicePause.asked);
  }

  @override
  Future<void> resume() async {
    if (_phase != VoiceRecordingPhase.paused) return;
    if (_opening case final under?) return under.future;
    await _open();
    if (_phase != VoiceRecordingPhase.paused) throw const CaptureCancelled();
    _emit(VoiceRecordingPhase.recording);
  }

  @override
  Future<VoiceOutput> stop() {
    switch (_phase) {
      case VoiceRecordingPhase.starting:
        unawaited(cancel());
      case VoiceRecordingPhase.recording || VoiceRecordingPhase.paused:
        _endOpening(const CaptureCancelled());
        _emit(VoiceRecordingPhase.finishing);
        unawaited(Future<void>.value().then((_) => _finish()));
      case VoiceRecordingPhase.finishing || VoiceRecordingPhase.done:
        break;
    }
    return output;
  }

  void _finish() {
    if (_phase == VoiceRecordingPhase.done) return;
    if (_owner.failNextStop case final error?) {
      _owner.failNextStop = null;
      return _fail(error);
    }
    _emit(VoiceRecordingPhase.done);
    _owner.files.add(outputPath);
    _output.complete(
      VoiceOutput(
        path: outputPath,
        size: _recorded.inMilliseconds * 4,
        duration: _recorded,
        waveform: waveform,
      ),
    );
  }

  @override
  Future<void> cancel() async => _fail(const CaptureCancelled());

  void _fail(CaptureException error) {
    if (_phase == VoiceRecordingPhase.done) return;
    _emit(VoiceRecordingPhase.done);
    _endOpening(error);
    if (!_started.isCompleted) _started.completeError(error);
    _output.completeError(error);
  }

  void _emit(
    VoiceRecordingPhase phase, {
    double level = 0,
    VoicePause? pause,
  }) => _state.value = VoiceRecordingState(
    phase: phase,
    elapsed: _recorded,
    level: level,
    pause: pause,
  );
}
