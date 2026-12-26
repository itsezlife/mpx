import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_capture/src/record/take_source.dart';
import 'package:mpx_capture/src/round/round_record_policy.dart';
import 'package:mpx_capture/src/round/round_video_recorder.dart';
import 'package:mpx_capture/src/transcode/transcoder.dart';
import 'package:mpx_capture/src/voice/voice_file_io.dart'
    if (dart.library.js_interop) 'package:mpx_capture/src/voice/voice_file_web.dart'
    as files;
import 'package:mpx_core/mpx_core.dart';

/// What a `CaptureRecordSession` records round videos with: a
/// [RoundVideoRecorder] under a claim of the [SoundArbiter].
///
/// The camera has one owner by itself. The microphone and the app's sound are
/// the arbiter's: the claim is filed before the camera opens and given up once
/// it is closed. A paused round keeps it, since its microphone stays open.
final class RoundTakeRecorder {
  /// Binds the parts.
  ///
  /// [transcoder] cuts a trimmed take; without it a round is not trimmed.
  const RoundTakeRecorder({
    required RoundVideoRecorder recorder,
    required SoundArbiter arbiter,
    Transcoder? transcoder,
  }) : _recorder = recorder,
       _arbiter = arbiter,
       _transcoder = transcoder;

  final RoundVideoRecorder _recorder;
  final SoundArbiter _arbiter;
  final Transcoder? _transcoder;

  /// Whether a take can be cut.
  @internal
  bool get cuts => _transcoder != null;

  /// Whether the question to the person is due; null when nobody can tell.
  @internal
  Future<bool?> wouldAsk() => _recorder.wouldAsk();

  /// The cameras there are; null when nobody can tell.
  @internal
  Future<Set<CameraFacing>?> listCameras() => _recorder.listCameras();

  /// What the camera a recording starts with will be able to do, with these
  /// [cameras] and what [policy] offers; null when nothing is known of it.
  @internal
  static RecordCamera? cameraOf(
    Set<CameraFacing>? cameras,
    RoundRecordPolicy policy,
  ) => switch (cameras) {
    null || Set(isEmpty: true) => null,
    final cameras => _describe(
      policy,
      cameras.contains(policy.config.camera)
          ? policy.config.camera
          : cameras.first,
      canSwitch: _maySwitch(policy, cameras),
    ),
  };

  static bool _maySwitch(
    RoundRecordPolicy policy,
    Set<CameraFacing>? cameras,
  ) => policy.switchesCamera && (cameras == null || cameras.length > 1);

  static RecordCamera _describe(
    RoundRecordPolicy policy,
    CameraFacing? facing, {
    required bool canSwitch,
    bool isSwitching = false,
    bool isFlashOn = false,
  }) {
    final lights = policy.lightsScreen && facing == CameraFacing.front;
    return RecordCamera(
      canSwitch: canSwitch,
      isSwitching: isSwitching,
      hasFlash: lights,
      isFlashOn: isFlashOn,
      lightsScreen: lights,
    );
  }

  /// Asks for the camera and the microphone.
  @internal
  Future<bool> requestPermission() => _recorder.requestPermission();

  /// Starts recording into [outputPath]. The recording is there at once, so
  /// that a press that ends early can cancel it. [policy] has the encoding and
  /// what the camera offers, [cameras] which cameras there are;
  /// nothing waits for them. [opensAfter] is called once the sound is given and
  /// holds the camera back.
  @internal
  TakeSource start({
    required String outputPath,
    required RoundRecordPolicy policy,
    Future<Set<CameraFacing>?>? cameras,
    Future<void> Function()? opensAfter,
  }) => _RoundTakeSource(_arbiter, policy)
    .._learn(cameras)
    .._begin(
      () => _recorder.start(outputPath: outputPath, config: policy.config),
      opensAfter,
    );

  /// Writes the kept part of [take] into [outputPath].
  @internal
  Future<RecordedTake> cut(
    RecordedTake take, {
    required String outputPath,
  }) async {
    final transcoder = _transcoder!;
    final source = await transcoder.probe(take.path);
    final trim = take.trim!;
    final output = await transcoder
        .compress(
          TranscodeRequest(
            sourcePath: take.path,
            outputPath: outputPath,
            preset: null,
            edits: PreparationEdits(
              recipe: EditRecipe(
                source: RecipeSource(
                  source.dimensions,
                  duration: source.duration,
                ),
                video: VideoPart(trim: VideoTrim(trim.start, trim.end)),
              ),
              // The recipe names no file.
              directory: '',
            ),
          ),
        )
        .output;
    return _takeOf(output).withViewOnce(viewOnce: take.viewOnce);
  }

  /// Deletes a finished file. Harmless when it is gone.
  @internal
  Future<void> delete(String path) => files.$deleteVoiceFile(path);

  static RecordedTake _takeOf(CaptureOutput output) => RecordedTake(
    path: output.path,
    kind: RecordKind.round,
    duration: output.duration,
  );
}

final class _RoundTakeSource extends ChangeNotifier implements TakeSource {
  _RoundTakeSource(this._arbiter, this._policy)
    : _canSwitch = RoundTakeRecorder._maySwitch(_policy, null) {
    _started.future.ignore();
    _granted.future.ignore();
  }

  static const CaptureFailed _interrupted = CaptureFailed(
    'the sound was taken',
    code: CaptureFailed.interrupted,
  );

  final SoundArbiter _arbiter;
  final RoundRecordPolicy _policy;
  final Completer<void> _started = Completer<void>();
  final Completer<void> _granted = Completer<void>();
  final Completer<void> _freed = Completer<void>();
  SoundHandle? _handle;
  RoundVideoRecording? _recording;

  /// The opening of the camera, which cannot be taken back while it runs.
  Future<void> _opening = Future<void>.value();
  TakeStand _stand = TakeStand.still;

  /// Until a change gives the same camera, where it was not known before.
  bool _canSwitch;
  bool _isSwitching = false;
  bool _isFlashOn = false;

  /// Whether it was cancelled or broke down.
  bool _isOver = false;

  /// Whether the sound was taken.
  bool _isTaken = false;

  @override
  Future<void> get started => _started.future;

  @override
  Future<void> get freed => _freed.future;

  @override
  Listenable get changes => this;

  @override
  TakeStand get stand => _stand;

  @override
  Duration get elapsed => _recording?.job.latest?.position ?? Duration.zero;

  @override
  double get level => 0;

  @override
  List<int> get waveform => const [];

  @override
  RecordPicture? get picture => switch (_recording) {
    // The frames come upright and mirrored already.
    RoundVideoRecording(:final textureId?, :final previewSize) => RecordPicture(
      textureId: textureId,
      size: previewSize,
      isStill: _isSwitching,
    ),
    _ => null,
  };

  @override
  RecordCamera get camera => RoundTakeRecorder._describe(
    _policy,
    _recording?.camera,
    canSwitch: _canSwitch,
    isSwitching: _isSwitching,
    isFlashOn: _isFlashOn,
  );

  void _go(TakeStand stand) {
    _stand = stand;
    if (stand != TakeStand.recording) _isFlashOn = false;
    notifyListeners();
  }

  // --- Start ---

  void _begin(
    Future<RoundVideoRecording> Function() open,
    Future<void> Function()? opensAfter,
  ) {
    final handle = _handle = _arbiter.file(
      const SoundClaim(SoundKind.roundRecording),
      onVerdict: _onVerdict,
    );
    _onVerdict(handle.verdict);
    _opening = _open(open, opensAfter);
  }

  Future<void> _open(
    Future<RoundVideoRecording> Function() open,
    Future<void> Function()? opensAfter,
  ) async {
    try {
      await _granted.future;
      await opensAfter?.call();
      if (_isOver) return;
      if (_isTaken) throw _interrupted;
      final recording = await open();
      if (_isOver || _isTaken) await _cancelJob(recording);
      if (_isOver) return;
      if (_isTaken) throw _interrupted;
      _recording = recording;
      final job = recording.job;
      job.progress.listen((_) {
        if (_stand == TakeStand.recording) notifyListeners();
      });
      unawaited(
        job.output.then<void>((_) {
          // As long as the recorder lets it be, or asked to stop.
          _free();
          if (!_isOver) _go(TakeStand.stopped);
        }, onError: (Object _) => _lose()),
      );
      _stand = TakeStand.recording;
      _started.complete();
    } on Object catch (error, stackTrace) {
      if (_isOver) return;
      _isOver = true;
      _free();
      _started.completeError(error, stackTrace);
    }
  }

  Future<void> _learn(Future<Set<CameraFacing>?>? cameras) async {
    final known = await cameras;
    // Without an answer a change tells.
    if (known == null) return;
    _canSwitch = RoundTakeRecorder._maySwitch(_policy, known);
    if (_stand == TakeStand.recording) notifyListeners();
  }

  // --- Controls ---

  @override
  void switchCamera() {
    if (_stand != TakeStand.recording || _isSwitching || !_canSwitch) return;
    _isSwitching = true;
    _isFlashOn = false;
    unawaited(_switch(_recording!));
    notifyListeners();
  }

  Future<void> _switch(RoundVideoRecording recording) async {
    final before = recording.camera;
    try {
      _canSwitch = await recording.switchCamera() != before;
    } on Object {
      // It records on with the camera it had.
    }
    _isSwitching = false;
    notifyListeners();
  }

  @override
  void setFlash({required bool on}) {
    if (_stand != TakeStand.recording || _isSwitching || !camera.hasFlash) {
      return;
    }
    _isFlashOn = on;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    if (_stand != TakeStand.recording) return;
    _go(TakeStand.still);
    try {
      await _recording!.pause();
    } on Object {
      // It would record on behind a paused session.
      await _cancelJob(_recording!);
      _lose();
    }
  }

  @override
  Future<void> resume() async {
    if (_stand != TakeStand.still) return;
    // At once: a pause that comes meanwhile has something to pause.
    _go(TakeStand.recording);
    try {
      await _recording!.resume();
    } on Object {
      if (_stand == TakeStand.recording) _go(TakeStand.still);
      rethrow;
    }
  }

  @override
  Future<RecordedTake> stop() async {
    final recording = _recording!;
    _isFlashOn = false;
    try {
      return RoundTakeRecorder._takeOf(await recording.stop());
    } on Object {
      // One that cannot be stopped would keep the camera.
      await _cancelJob(recording);
      rethrow;
    }
  }

  @override
  Future<void> cancel() async {
    if (_isOver) return _freed.future;
    _isOver = true;
    if (!_started.isCompleted) {
      _started.completeError(const CaptureCancelled(), StackTrace.current);
    }
    if (!_granted.isCompleted) _granted.completeError(const CaptureCancelled());
    await _opening;
    if (_recording case final recording?) await _cancelJob(recording);
    _free();
  }

  static Future<void> _cancelJob(RoundVideoRecording recording) async {
    try {
      await recording.job.cancel();
    } on Object {
      // The job is over with its cancel, whatever the platform said.
    }
  }

  // --- The sound ---

  void _onVerdict(SoundVerdict verdict) {
    switch (verdict) {
      case SoundVerdict$GoOn(playing: true) || SoundVerdict$GoOnAtLevel():
        if (!_granted.isCompleted) _granted.complete();
      case SoundVerdict$Refused(:final reason):
        _take(CaptureRefused(reason));
      case SoundVerdict$Pause() ||
          SoundVerdict$Stop() ||
          SoundVerdict$GoOn(playing: false):
        _take(_interrupted);
      case SoundVerdict$Wait():
        break;
    }
  }

  void _take(CaptureException error) {
    if (_isTaken || _isOver) return;
    _isTaken = true;
    if (!_granted.isCompleted) _granted.completeError(error);
    if (_recording != null) _go(TakeStand.stopped);
  }

  void _lose() {
    _free();
    if (_isOver) return;
    _isOver = true;
    _go(TakeStand.lost);
  }

  /// Gives the claim up: the camera and its microphone are closed.
  void _free() {
    if (_freed.isCompleted) return;
    _handle
      ?..answer(SoundAnswer.done)
      ..dispose();
    _freed.complete();
  }
}
