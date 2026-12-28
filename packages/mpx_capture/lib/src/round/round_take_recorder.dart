import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/diagnostics/record_op.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_capture/src/record/take_source.dart';
import 'package:mpx_capture/src/round/round_camera_memory.dart';
import 'package:mpx_capture/src/round/round_record_policy.dart';
import 'package:mpx_capture/src/round/round_video_recorder.dart';
import 'package:mpx_capture/src/transcode/transcoder.dart';
import 'package:mpx_capture/src/voice/capture_claim.dart';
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
  /// [camera] keeps the last camera over restarts, where the policy remembers
  /// it; without it the session does while it lives.
  const RoundTakeRecorder({
    required RoundVideoRecorder recorder,
    required SoundArbiter arbiter,
    Transcoder? transcoder,
    RoundCameraMemory? camera,
  }) : _recorder = recorder,
       _arbiter = arbiter,
       _transcoder = transcoder,
       _memory = camera;

  final RoundVideoRecorder _recorder;
  final SoundArbiter _arbiter;
  final Transcoder? _transcoder;
  final RoundCameraMemory? _memory;

  /// Which camera a recording by [policy] starts with, one for a session.
  @internal
  RoundCameraChoice choiceBy(RoundRecordPolicy policy) =>
      RoundCameraChoice(policy, _memory);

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
  ) {
    if (cameras == null || cameras.isEmpty) return null;
    final facing = cameras.contains(policy.config.camera)
        ? policy.config.camera
        : cameras.first;
    return _describe(
      policy,
      facing,
      canSwitch: _maySwitch(policy, cameras),
      // Nearly every back camera has a light; an open one tells.
      hasTorch: facing == CameraFacing.back,
    );
  }

  static bool _maySwitch(
    RoundRecordPolicy policy,
    Set<CameraFacing>? cameras,
  ) => policy.switchesCamera && (cameras == null || cameras.length > 1);

  static RecordCamera _describe(
    RoundRecordPolicy policy,
    CameraFacing? facing, {
    required bool canSwitch,
    bool hasTorch = false,
    double largestZoom = double.infinity,
    bool isSwitching = false,
    bool wantsFlash = false,
  }) {
    final screen = policy.lightsScreen && facing == CameraFacing.front;
    // A front camera's own light is rare, and the screen's is softer.
    final hasFlash = screen || (policy.lightsTorch && hasTorch);
    return RecordCamera(
      canSwitch: canSwitch,
      isSwitching: isSwitching,
      hasFlash: hasFlash,
      isFlashOn: hasFlash && wantsFlash,
      lightsScreen: screen,
      canZoom: policy.zoom != null && largestZoom > 1,
    );
  }

  /// Asks for the camera and the microphone.
  @internal
  Future<bool> requestPermission() => _recorder.requestPermission();

  /// Starts recording into [outputPath]. The recording is there at once, so
  /// that a press that ends early can cancel it. [policy] has the encoding and
  /// what the camera offers, [cameras] which cameras there are;
  /// nothing waits for them. [onCamera] is told which one records, as it opens
  /// and after a change. [opensAfter] is called once the sound is given and
  /// holds the camera back.
  @internal
  TakeSource start({
    required String outputPath,
    required RoundRecordPolicy policy,
    ValueChanged<CameraFacing>? onCamera,
    Future<Set<CameraFacing>?>? cameras,
    Future<void> Function()? opensAfter,
  }) => _RoundTakeSource(_arbiter, policy, onCamera)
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
    return _takeOf(
      output,
    ).withViewOnce(viewOnce: take.viewOnce).withCover(take.cover);
  }

  /// Deletes a finished file. Harmless when it is gone.
  @internal
  Future<void> delete(String path) => files.$deleteTakeFile(path);

  static RecordedTake _takeOf(CaptureOutput output) => RecordedTake(
    path: output.path,
    kind: RecordKind.round,
    duration: output.duration,
    cover: output.cover,
  );
}

final class _RoundTakeSource extends ChangeNotifier implements TakeSource {
  _RoundTakeSource(this._arbiter, this._policy, this._onCamera)
    : _canSwitch = RoundTakeRecorder._maySwitch(_policy, null) {
    _started.future.ignore();
  }

  final SoundArbiter _arbiter;
  final RoundRecordPolicy _policy;
  final ValueChanged<CameraFacing>? _onCamera;
  final Completer<void> _started = Completer<void>();
  late final CaptureClaim _claim = CaptureClaim(_take);
  final Completer<void> _freed = Completer<void>();
  RoundVideoRecording? _recording;

  /// The opening of the camera, which cannot be taken back while it runs.
  Future<void> _opening = Future<void>.value();
  TakeStand _stand = TakeStand.still;

  /// Until a change gives the same camera, where it was not known before.
  bool _canSwitch;
  bool _isSwitching = false;

  /// Whether the light is on, or will be with the next camera that has one.
  bool _wantsFlash = false;

  /// Bumped by every word to the camera's own light: only the last one's
  /// answer counts.
  int _torchTurn = 0;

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
    // The frames come upright, and mirrored where they are to be.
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
    hasTorch: _recording?.hasTorch ?? false,
    largestZoom: _recording?.largestZoom ?? double.infinity,
    isSwitching: _isSwitching,
    wantsFlash: _wantsFlash,
  );

  void _go(TakeStand stand) {
    _stand = stand;
    if (stand != TakeStand.recording) {
      _dropFlash();
      _dropZoom();
    }
    notifyListeners();
  }

  // --- Start ---

  void _begin(
    Future<RoundVideoRecording> Function() open,
    Future<void> Function()? opensAfter,
  ) {
    _claim.file(_arbiter, const SoundClaim(SoundKind.roundRecording));
    _opening = _open(open, opensAfter);
  }

  Future<void> _open(
    Future<RoundVideoRecording> Function() open,
    Future<void> Function()? opensAfter,
  ) async {
    try {
      await _claim.granted;
      await opensAfter?.call();
      if (_isOver) return;
      if (_isTaken) throw CaptureClaim.interrupted;
      final recording = await open();
      if (_isOver || _isTaken) await _cancelJob(recording);
      if (_isOver) return;
      if (_isTaken) throw CaptureClaim.interrupted;
      _recording = recording;
      _onCamera?.call(recording.camera);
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
    _dropZoom();
    // The recorder puts its light out with the change.
    _torchTurn++;
    if (!_policy.keepsFlash) _wantsFlash = false;
    unawaited(_switch(_recording!));
    notifyListeners();
  }

  Future<void> _switch(RoundVideoRecording recording) async {
    final before = recording.camera;
    try {
      final now = await recording.switchCamera();
      _canSwitch = now != before;
      _onCamera?.call(now);
    } on Object {
      // It records on with the camera it had.
    }
    _isSwitching = false;
    // One that stood still or ended meanwhile has none wanted any more.
    if (_wantsFlash) _light(on: true);
    notifyListeners();
  }

  @override
  void setFlash({required bool on}) {
    if (_stand != TakeStand.recording || _isSwitching || !camera.hasFlash) {
      return;
    }
    if (_wantsFlash == on) return;
    _wantsFlash = on;
    _light(on: on);
    notifyListeners();
  }

  /// Turns the camera's own light, where that is what lights.
  void _light({required bool on}) {
    if (camera case RecordCamera(hasFlash: true, lightsScreen: false)) {
      unawaited(_turnTorch(_recording!, on: on));
    }
  }

  Future<void> _turnTorch(
    RoundVideoRecording recording, {
    required bool on,
  }) async {
    final turn = ++_torchTurn;
    bool isOn;
    try {
      isOn = await recording.setTorch(on: on);
    } on Object {
      isOn = false;
    }
    // The button shows what the light does.
    if (turn != _torchTurn || isOn == _wantsFlash) return;
    _wantsFlash = isOn;
    notifyListeners();
  }

  // --- The zoom ---

  double _zoom = 1;

  /// The nearest of the pinch under way, and where its fingers are.
  double _nearest = 1;
  double? _pinched;

  /// Whether the camera went back under fingers that are still down.
  bool _isPinchLost = false;

  /// What the camera is still to be told while it works on the last word.
  double? _nextZoom;
  Duration _nextOver = Duration.zero;
  bool _isZooming = false;

  @override
  void zoom(double scale) {
    final rules = _policy.zoom;
    if (_stand != TakeStand.recording ||
        _isSwitching ||
        _isPinchLost ||
        rules == null ||
        !camera.canZoom ||
        !scale.isFinite ||
        scale <= 0) {
      return;
    }
    final next = rules.next(
      _pinched == null ? 1 : _zoom,
      from: _pinched ?? 1,
      to: scale,
      cameraLargest: _recording!.largestZoom,
    );
    _pinched = scale;
    if (next == _zoom) return;
    _zoom = next;
    if (next > _nearest) _nearest = next;
    _tellZoom(next, Duration.zero);
  }

  @override
  void endZoom() {
    _isPinchLost = false;
    if (_pinched == null) return;
    final from = _zoom;
    final nearest = _nearest;
    _dropZoom();
    _isPinchLost = false;
    if (nearest <= 1) return;
    if (from > 1) _tellZoom(1, _policy.zoom!.backFrom(from));
    MpxDiagnostics.current.emit(
      MpxEventLevel.debug,
      RecordOp.cameraZoomed,
      fields: () => {
        'camera': _recording!.camera.name,
        'nearest': nearest,
        'largestZoom': _recording!.largestZoom,
      },
    );
  }

  /// The camera is at its own width, or goes there by itself. What is left of
  /// a pinch counts no more.
  void _dropZoom() {
    if (_pinched != null) _isPinchLost = true;
    _zoom = 1;
    _nearest = 1;
    _pinched = null;
    _nextZoom = null;
  }

  /// Moves come faster than a camera follows: only the last one waits.
  void _tellZoom(double ratio, Duration over) {
    _nextZoom = ratio;
    _nextOver = over;
    if (!_isZooming) unawaited(_followZoom(_recording!));
  }

  Future<void> _followZoom(RoundVideoRecording recording) async {
    _isZooming = true;
    for (var ratio = _nextZoom; ratio != null; ratio = _nextZoom) {
      _nextZoom = null;
      try {
        await recording.setZoom(ratio, over: _nextOver);
      } on Object {
        // It records on as near as it was.
      }
    }
    _isZooming = false;
  }

  void _dropFlash() {
    _torchTurn++;
    _wantsFlash = false;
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
    _dropFlash();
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
    _claim.cancel();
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

  void _take(CaptureException _) {
    if (_isTaken || _isOver) return;
    _isTaken = true;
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
    _claim.giveUp();
    _freed.complete();
  }
}
