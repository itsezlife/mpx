import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/diagnostics/record_op.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_capture/src/record/record_at_longest.dart';
import 'package:mpx_capture/src/record/record_preview_player.dart';
import 'package:mpx_capture/src/record/record_session_policy.dart';
import 'package:mpx_capture/src/record/take_source.dart';
import 'package:mpx_capture/src/record/voice_take_source.dart';
import 'package:mpx_capture/src/round/round_camera_memory.dart';
import 'package:mpx_capture/src/round/round_record_policy.dart';
import 'package:mpx_capture/src/round/round_take_recorder.dart';
import 'package:mpx_capture/src/round/round_video_recorder.dart';
import 'package:mpx_capture/src/speech/dictation_recorder.dart';
import 'package:mpx_capture/src/speech/speech_text.dart';
import 'package:mpx_capture/src/voice/pcm_capture_hand.dart';
import 'package:mpx_capture/src/voice/voice_recorder.dart';
import 'package:mpx_core/mpx_core.dart';

/// The [RecordSession] over the recorders of this package. A host creates one
/// per app and hands it out as the contract's type.
///
/// It records voices, and round videos where it is given a
/// [RoundTakeRecorder]. A finished round cannot be recorded on.
final class CaptureRecordSession implements RecordSession {
  /// Creates a session in idle.
  ///
  /// Without [round] a round video is refused; a host then offers one kind.
  /// Without [preview] a take is not heard before it is sent, and a round has
  /// no picture there.
  /// Without [speech] no voice is written down, and without [dictation] too
  /// nothing is dictated.
  /// [createPath] names the file of each recording, a new one every time; the
  /// session deletes the files it has no use for, and a file that was sent is
  /// the host's. [lifecycle] says when the app is out of sight. [startSound]
  /// plays the sound of a raised start and completes when it is over
  /// ([RecordSessionPolicy.startSoundWhenRaised]).
  CaptureRecordSession({
    required VoiceRecorder voice,
    required RecordTakeStore store,
    required RecordSender sender,
    required RecordSessionPolicy policy,
    required String Function(RecordKind kind) createPath,
    RoundTakeRecorder? round,
    RecordPreviewPlayer? preview,
    RecordSpeech? speech,
    DictationRecorder? dictation,
    RecordRules rules = const RecordRules(),
    PlaybackLifecycleSource? lifecycle,
    Future<void> Function()? startSound,
  }) : _voice = voice,
       _round = round,
       _player = preview,
       _speech = speech,
       _dictation = dictation,
       _store = store,
       _sender = sender,
       _policy = policy,
       _createPath = createPath,
       _rules = rules,
       _lifecycle = lifecycle,
       _startSound = startSound {
    _lifecycle?.addListener(_onLifecycle);
  }

  final VoiceRecorder _voice;
  final RoundTakeRecorder? _round;
  late final RoundCameraChoice? _camera = _round?.choiceBy(_policy.round);
  final RecordPreviewPlayer? _player;
  final RecordSpeech? _speech;
  final DictationRecorder? _dictation;
  final RecordTakeStore _store;
  final RecordSender _sender;
  final RecordSessionPolicy _policy;
  final String Function(RecordKind kind) _createPath;
  final RecordRules _rules;
  final PlaybackLifecycleSource? _lifecycle;
  final Future<void> Function()? _startSound;

  final ValueNotifier<RecordPhase> _phase = ValueNotifier(
    const RecordPhase.idle(),
  );
  final StreamController<RecordCue> _cues = StreamController.broadcast(
    sync: true,
  );

  /// Bumped by whatever makes an answer still awaited worthless.
  int _turn = 0;

  /// Whether the recording that starts is locked once it records.
  bool _locks = false;

  /// The recorder's side of the recording under way; null in idle, in a
  /// preview and before the recorder was asked.
  _Live? _live;

  /// The latest recording, which may still hold its devices.
  _Live? _last;

  /// The text of the take in the preview, while words may still come.
  SpeechText? _previewText;

  /// The dictation that starts or is under way, until its end.
  _Dictating? _dictating;

  /// The microphone of the latest dictation, which may still be open.
  DictationSource? _lastDictation;

  /// The take the host was given and has not answered for.
  _LeavingTake? _leavingTake;

  /// The end that waits for its last words, as the phase says.
  _Waiting? _waiting;

  /// The ends that wait for an owner that left.
  final Set<_Waiting> _leftWaiting = {};

  /// The texts of takes in the store whose last words are still to come, by the
  /// path of the take.
  final Map<String, SpeechText> _leftTexts = {};

  /// The work for owners that left.
  Future<void> _leaving = Future<void>.value();

  /// The take of the preview as it is heard and seen.
  TakePreview? _heard;

  /// The closing of the latest one, whose file is free after it.
  Future<void> _closing = Future<void>.value();

  /// The work with the store and with files, in order.
  Future<void> _keeping = Future<void>.value();
  bool _disposed = false;

  @override
  ValueListenable<RecordPhase> get phase => _phase;

  @override
  Stream<RecordCue> get cues => _cues.stream;

  @override
  RecordSkinPolicy get skin => _policy.skin;

  @override
  Duration? longestOf(RecordKind kind) => _limits(kind).longest;

  void _go(RecordPhase phase, [RecordCue? cue]) {
    if (_disposed) return;
    final before = _heard;
    final next = _heardIn(phase);
    final after = _heard;
    _phase.value = next;
    // Once nobody paints its picture any more.
    if (before != after) _close(before);
    if (cue != null && !_disposed) _cues.add(cue);
  }

  /// [phase] with how its take is heard and seen. The player is open for as
  /// long as the take is in the preview.
  RecordPhase _heardIn(RecordPhase phase) {
    // It is passed through, and may lead back to the same preview.
    if (phase is RecordPhase$Refused) return phase;
    if (phase is! RecordPhase$Preview) {
      _heard = null;
      return phase;
    }
    final RecordPhase$Preview(:take, :playback) = phase;
    if (_heard?.path != take.path) {
      _heard = _player?.open(
        take,
        policy: _policy.preview,
        onChange: _onHeard,
        // It may have been gone for a send that was not taken.
        at: playback?.position,
      );
    }
    final heard = _heard;
    if (heard == null) return phase;
    return _preview(
      phase.ownerKey,
      take,
      offersViewOnce: phase.offersViewOnce,
      playback: heard.playback,
      picture: heard.picture,
    );
  }

  void _onHeard() {
    if (_phase.value case final RecordPhase$Preview preview) _go(preview);
  }

  /// Does [act] to the player of the preview, if there is one.
  void _toHeard(void Function(TakePreview heard) act) {
    if (_phase.value is! RecordPhase$Preview) return;
    if (_heard case final heard?) {
      act(heard);
      _onHeard();
    }
  }

  void _close(TakePreview? heard) {
    if (heard != null) _closing = heard.close();
  }

  RecordPhase$Preview _preview(
    Object ownerKey,
    RecordedTake take, {
    required bool offersViewOnce,
    RecordPlayback? playback,
    RecordPicture? picture,
  }) => RecordPhase$Preview(
    ownerKey: ownerKey,
    take: take,
    offersViewOnce: offersViewOnce,
    canRecordOn: _canRecordOn(take.kind),
    trimRules: _trimRulesOf(take),
    playback: playback,
    picture: picture,
    speech: _previewText?.state,
  );

  /// The recorder of round videos writes a whole file and cannot go on after
  /// it.
  static bool _canRecordOn(RecordKind kind) => kind == RecordKind.voice;

  /// How [take] may be cut; null when it may not.
  RecordTrimRules? _trimRulesOf(RecordedTake take) {
    final rules = switch (take.kind) {
      RecordKind.voice => _policy.trim,
      RecordKind.round when _round?.cuts ?? false => _policy.round.trim,
      RecordKind.round => null,
    };
    return (rules?.offersFor(take.duration) ?? false) ? rules : null;
  }

  void _idle(RecordKind kind, [RecordCue? cue]) {
    _turn++;
    _live?.dropText();
    _live = null;
    _dictating = null;
    _waiting = null;
    _previewText?.drop();
    _previewText = null;
    _go(RecordPhase.idle(kind: kind), cue);
  }

  bool _isStale(int turn) => _disposed || turn != _turn;

  /// Tells of a refusal, and goes on to [then] in the same turn.
  void _refuse(Object ownerKey, RecordRefusal reason, RecordPhase then) {
    _turn++;
    _live = null;
    _dictating = null;
    _go(
      RecordPhase.refused(ownerKey: ownerKey, kind: then.kind, reason: reason),
      RecordCue.refused,
    );
    _go(then);
  }

  /// Why a start or a resume ended with [error], which is reported where the
  /// refusal does not say it.
  static RecordRefusal _reasonOf(Object error, StackTrace stackTrace) {
    switch (error) {
      case CaptureRefused(:final reason):
        return RecordRefusal.sound(reason);
      case CapturePermissionDenied():
        return const RecordRefusal.permission();
      default:
        _report(RecordOp.notStarted, error, stackTrace);
        return const RecordRefusal.failed();
    }
  }

  static void _report(
    RecordOp op,
    Object error,
    StackTrace stackTrace, {
    MpxEventLevel level = MpxEventLevel.error,
    bool isText = false,
  }) => MpxDiagnostics.current.emit(
    level,
    op,
    fields: isText ? () => const {'text': true} : null,
    error: error,
    stackTrace: stackTrace,
  );

  // --- Start ---

  @override
  bool start(Object ownerKey, {bool raised = false}) {
    final before = _phase.value;
    if (_disposed || before is! RecordPhase$Idle) return false;
    _locks = false;
    final turn = ++_turn;
    _go(RecordPhase.starting(ownerKey: ownerKey, kind: before.kind));
    unawaited(_start(turn, ownerKey, before.kind, raised: raised));
    return true;
  }

  Future<void> _start(
    int turn,
    Object ownerKey,
    RecordKind kind, {
    required bool raised,
  }) async {
    RecordRefusal? refusal;
    Future<Set<CameraFacing>?>? cameras;
    Future<RoundRecordPolicy>? round;
    try {
      refusal = await _mayStart(ownerKey, kind);
      if (_isStale(turn)) return;
      if (refusal == null) {
        if (kind == RecordKind.round) {
          cameras = _round!.listCameras();
          round = _camera!.next();
          unawaited(_describeCamera(turn, cameras, round));
        }
        switch (await _access(turn, kind)) {
          case _Access.granted:
            break;
          case _Access.startAgain:
            if (!_isStale(turn)) _idle(kind);
            return;
          case _Access.denied:
            refusal = const RecordRefusal.permission();
        }
        if (_isStale(turn)) return;
      }
      if (refusal == null) {
        _step(RecordStartStep.opening);
        if (_isStale(turn)) return;
        if (_last case final last?
            when last.kind == RecordKind.round || kind == RecordKind.round) {
          // Two recorders do not wait for each other's microphone.
          await last.source.freed;
          if (_isStale(turn)) return;
        }
        final policy = await round;
        if (_isStale(turn)) return;
        final live = _live = _record(
          kind,
          round: policy,
          raised: raised,
          cameras: cameras,
          transcript: kind == RecordKind.voice && _transcribes(ownerKey)
              ? _write(ownerKey)
              : null,
        );
        await live.source.started;
        if (_isStale(turn)) return;
        final recording = LiveRecording(
          ownerKey: ownerKey,
          kind: kind,
          offersViewOnce: _rules.offersViewOnce(ownerKey, kind),
          picture: live.source.picture,
          camera: live.source.camera,
        );
        if (_locks) live.transcript?.goLive();
        _go(
          _locks
              ? RecordPhase.recordingLocked(
                  recording.copyWith(speech: live.transcript?.state),
                )
              : RecordPhase.recordingHeld(recording),
          raised ? RecordCue.raised : RecordCue.started,
        );
        return _follow(live);
      }
    } on Object catch (error, stackTrace) {
      refusal = _reasonOf(error, stackTrace);
    }
    if (_isStale(turn)) return;
    _drop(_live);
    _refuse(ownerKey, refusal, RecordPhase.idle(kind: kind));
  }

  Future<RecordRefusal?> _mayStart(Object ownerKey, RecordKind kind) async {
    if (!await _rules.mayStart(ownerKey, kind)) {
      return const RecordRefusal.notAllowed();
    }
    return switch (kind) {
      RecordKind.voice => null,
      RecordKind.round => _round == null ? const RecordRefusal.failed() : null,
    };
  }

  /// Tells how far the start under way is. One that turned into a locked
  /// dictation has no steps any more.
  void _step(RecordStartStep step) {
    if (_phase.value case final RecordPhase$Starting starting) {
      _go(starting.copyWith(step: step));
    }
  }

  /// Tells of the camera while the start goes on: the first look at the
  /// [cameras] can take as long as the opening of one.
  Future<void> _describeCamera(
    int turn,
    Future<Set<CameraFacing>?> cameras,
    Future<RoundRecordPolicy> round,
  ) async {
    final camera = RoundTakeRecorder.cameraOf(await cameras, await round);
    if (camera == null || _isStale(turn)) return;
    if (_phase.value case final RecordPhase$Starting starting) {
      _go(starting.copyWith(camera: camera));
    }
  }

  /// Whether [kind] may be recorded, after a question to the person where one
  /// is due. The recorder of a round asks for the camera too.
  Future<_Access> _access(int turn, RecordKind kind) async {
    final microphone = await _voice.access();
    if (microphone == MicrophonePermission.denied) return _Access.denied;
    if (kind == RecordKind.voice &&
        microphone == MicrophonePermission.granted) {
      return _Access.granted;
    }
    if (_isStale(turn)) return _Access.startAgain;
    final asks =
        (kind == RecordKind.round ? await _round!.wouldAsk() : null) ??
        microphone == MicrophonePermission.undecided;
    if (_isStale(turn)) return _Access.startAgain;
    if (asks) {
      _step(RecordStartStep.asking);
      if (_isStale(turn)) return _Access.startAgain;
    }
    final isAllowed = await switch (kind) {
      RecordKind.voice => _voice.requestPermission(),
      RecordKind.round => _round!.requestPermission(),
    };
    if (!isAllowed) return _Access.denied;
    return asks && !_policy.startsAfterPrompt
        ? _Access.startAgain
        : _Access.granted;
  }

  _Live _record(
    RecordKind kind, {
    bool raised = false,
    RecordedTake? onto,
    RoundRecordPolicy? round,
    Future<Set<CameraFacing>?>? cameras,
    SpeechText? transcript,
  }) {
    final outputPath = _createPath(kind);
    final startSound = raised && _policy.startSoundWhenRaised
        ? _startSound
        : null;
    final dictation = _lastDictation?.freed;
    final opensAfter = dictation == null
        ? startSound
        : () async {
            await dictation;
            await startSound?.call();
          };
    return _last = _Live(
      switch (kind) {
        RecordKind.voice => VoiceTakeSource(
          _voice.start(
            outputPath: outputPath,
            onto: onto,
            // One started at the ear ends when the phone leaves it.
            claim: raised
                ? const SoundClaim(
                    SoundKind.voiceRecording,
                    output: SoundOutput.earpiece(),
                  )
                : const SoundClaim(SoundKind.voiceRecording),
            opensAfter: opensAfter,
            onSound: transcript?.hear,
          ),
        ),
        RecordKind.round => _round!.start(
          outputPath: outputPath,
          policy: round ?? _policy.round,
          onCamera: _camera!.use,
          cameras: cameras,
          opensAfter: opensAfter,
        ),
      },
      kind: kind,
      onto: onto,
      transcript: transcript,
      before: onto == null ? null : _previewText,
    );
  }

  // --- While it records ---

  /// Follows the recorder from now on; the phase records.
  void _follow(_Live live) {
    live.hasStarted = true;
    final changes = live.source.changes;
    void changed() {
      if (_disposed || live.ending != null || !identical(live, _live)) {
        return changes.removeListener(changed);
      }
      _onRecorder(live);
    }

    changes.addListener(changed);
    changed();
  }

  void _onRecorder(_Live live) {
    switch (live.source.stand) {
      case TakeStand.recording:
        _tell(live);
      case TakeStand.stopped:
        _end();
      case TakeStand.lost:
        _loseLive(live, _phase.value.ownerKey!);
      case TakeStand.still:
        // The camera may still have been changing.
        if (_phase.value case RecordPhase$Paused(:final recording)) {
          _go(RecordPhase.paused(_still(recording, live)));
        }
    }
  }

  /// [recording] as it stands still in [live].
  static LiveRecording _still(LiveRecording recording, _Live live) =>
      recording.copyWith(
        level: 0,
        picture: live.source.picture,
        camera: live.source.camera,
      );

  ({Duration shortest, Duration? longest, RecordAtLongest atLongest}) _limits(
    RecordKind kind,
  ) => switch (kind) {
    RecordKind.voice => (
      shortest: _policy.shortest,
      longest: _policy.longest,
      atLongest: _policy.atLongest,
    ),
    RecordKind.round => (
      shortest: _policy.round.shortest,
      // The recorder ends it there whatever the policy says.
      longest: _policy.round.longest < _policy.round.config.maxDuration
          ? _policy.round.longest
          : _policy.round.config.maxDuration,
      atLongest: _policy.round.atLongest,
    ),
  };

  void _tell(_Live live) {
    final source = live.source;
    final elapsed = source.elapsed;
    LiveRecording now(LiveRecording recording) => recording.copyWith(
      elapsed: elapsed,
      level: source.level,
      waveform: source.waveform,
      picture: source.picture,
      camera: source.camera,
    );
    final isHeld = _phase.value is RecordPhase$RecordingHeld;
    switch (_phase.value) {
      case RecordPhase$RecordingHeld(:final recording):
        _go(RecordPhase.recordingHeld(now(recording)));
      case RecordPhase$RecordingLocked(:final recording):
        _go(RecordPhase.recordingLocked(now(recording)));
      case RecordPhase():
        return;
    }
    final (:longest, :atLongest, shortest: _) = _limits(live.kind);
    // A listener may have ended it.
    if (longest == null || elapsed < longest || live.ending != null) return;
    switch (atLongest) {
      case RecordAtLongest.send:
      case RecordAtLongest.sendHeld when isHeld:
        send();
        // The host said no, and it cannot go on.
        if (_recording != null) _end();
      case RecordAtLongest.sendHeld:
      case RecordAtLongest.preview:
        _end();
    }
  }

  void _onLifecycle() {
    if (!_policy.endsInBackground) return;
    switch (_lifecycle?.state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        if (_dictated != null) return _leaveDictation();
        pausePreview();
        _phase.value is RecordPhase$Starting ? cancel() : _end();
      case AppLifecycleState.resumed:
      case AppLifecycleState.inactive:
      case null:
        break;
    }
  }

  /// What records now; null while it stands still or is still starting.
  TakeSource? get _recordingSource => switch (_phase.value) {
    RecordPhase$RecordingHeld() ||
    RecordPhase$RecordingLocked() when _live?.ending == null => _live?.source,
    RecordPhase() => null,
  };

  @override
  void switchCamera() => _recordingSource?.switchCamera();

  @override
  void setFlash({required bool on}) => _recordingSource?.setFlash(on: on);

  @override
  void zoom(double scale) => _recordingSource?.zoom(scale);

  @override
  void endZoom() => _recordingSource?.endZoom();

  @override
  void lock() {
    switch (_phase.value) {
      case RecordPhase$Starting():
        _locks = true;
      case RecordPhase$RecordingHeld(:final recording):
        final transcript = _live?.transcript?..goLive();
        _go(
          RecordPhase.recordingLocked(
            recording.copyWith(speech: transcript?.state),
          ),
          RecordCue.locked,
        );
      case RecordPhase$DictatingHeld(:final dictation):
        _go(RecordPhase.dictatingLocked(dictation), RecordCue.locked);
      case RecordPhase():
        break;
    }
  }

  @override
  void pause() {
    if (_dictating != null) return _pauseDictation();
    final live = _live;
    if (live == null) return;
    if (_phase.value
        case RecordPhase$RecordingHeld(:final recording) ||
            RecordPhase$RecordingLocked(:final recording)) {
      // One that goes on from a take has nothing of its own yet.
      if (live.ending != null || !live.hasStarted) return _end();
      _turn++;
      // The last of its sound comes with the pause.
      unawaited(
        live.source.pause().whenComplete(() => live.transcript?.pause()),
      );
      _go(RecordPhase.paused(_still(recording, live)), RecordCue.paused);
    }
  }

  @override
  void resume() {
    switch (_phase.value) {
      case RecordPhase$Paused(:final recording):
        final live = _live!;
        // It is ending into a preview that nothing goes on from.
        if (live.ending != null && !_canRecordOn(live.kind)) return;
        final turn = ++_turn;
        final before = _phase.value;
        // One that was never locked is written down from now on.
        final transcript = live.ending == null
            ? (live.transcript?..goLive())
            : null;
        _go(
          RecordPhase.recordingLocked(
            recording.copyWith(speech: transcript?.state),
          ),
        );
        unawaited(
          live.ending == null
              ? _goOn(turn, live, before)
              : _goOnFromEnding(turn, live, recording),
        );
      case final RecordPhase$Preview preview when preview.canRecordOn:
        _recordOn(preview);
      case RecordPhase$DictationPaused():
        _resumeDictation();
      case RecordPhase():
        break;
    }
  }

  Future<void> _goOn(int turn, _Live live, RecordPhase before) async {
    try {
      await live.source.resume();
    } on Object catch (error, stackTrace) {
      if (_isStale(turn)) return;
      _refuse(before.ownerKey!, _reasonOf(error, stackTrace), before);
      _live = live;
      return;
    }
    if (_isStale(turn)) return;
    _go(_phase.value, RecordCue.resumed);
    _onRecorder(live);
  }

  /// Goes on from a stop whose take is not there yet.
  Future<void> _goOnFromEnding(
    int turn,
    _Live live,
    LiveRecording recording,
  ) async {
    final take = await _takeOf(turn, live, recording.ownerKey);
    if (take == null) return;
    final preview = _previewOf(recording, take, live);
    _live = null;
    _keep(recording.ownerKey, preview.take, live.onto);
    _recordOn(preview);
  }

  void _recordOn(RecordPhase$Preview preview) {
    final turn = ++_turn;
    final RecordPhase$Preview(:ownerKey, :take) = preview;
    // Before the microphone is asked for, which waits for its end.
    _close(_heard);
    _heard = null;
    final written = take.keptTranscript;
    // Without what was said before, the text would lack its beginning.
    final transcript = written == null || !_transcribes(ownerKey)
        ? null
        : (_write(
            ownerKey,
            before: written,
            at: take.keptDuration,
            following: _previewText,
            kept: take.trim,
          )..goLive());
    final live = _live = _record(take.kind, onto: take, transcript: transcript);
    _previewText = null;
    _go(
      RecordPhase.recordingLocked(
        LiveRecording(
          ownerKey: ownerKey,
          kind: take.kind,
          elapsed: take.keptDuration,
          waveform: take.waveform,
          offersViewOnce: preview.offersViewOnce,
          viewOnce: take.viewOnce,
          speech: transcript?.state,
        ),
      ),
    );
    unawaited(() async {
      try {
        await live.source.started;
      } on Object catch (error, stackTrace) {
        if (_isStale(turn)) return;
        live.transcript?.drop();
        _previewText = live.before;
        _refuse(ownerKey, _reasonOf(error, stackTrace), _refreshed(preview));
        return;
      }
      if (_isStale(turn)) return;
      _go(_phase.value, RecordCue.resumed);
      _follow(live);
    }());
  }

  // --- The end ---

  @override
  void stopToPreview() {
    if (!_dropsStarting()) _end();
  }

  /// Ends the recording into its preview, unless it is too short. It stands
  /// still until the take is there.
  void _end() {
    final live = _live;
    final recording = _recording;
    if (live == null || recording == null || _dropsShort(recording)) return;
    final turn = ++_turn;
    final taking = _takeOf(turn, live, recording.ownerKey);
    _go(RecordPhase.paused(_still(recording, live)));
    unawaited(() async {
      final take = await taking;
      if (take == null) return;
      // View once may have changed since.
      final last = _recording ?? recording;
      final preview = _previewOf(last, take, live);
      _live = null;
      _keep(preview.ownerKey, preview.take, live.onto);
      _go(preview, RecordCue.stopped);
    }());
  }

  /// The finished take of [live], or null when it is of no use any more; a
  /// failure was then told.
  Future<RecordedTake?> _takeOf(int turn, _Live live, Object ownerKey) async {
    try {
      final take = await live.end();
      return _isStale(turn) ? null : take;
    } on Object catch (error, stackTrace) {
      if (_isStale(turn)) return null;
      _report(RecordOp.takeLost, error, stackTrace);
      _loseLive(live, ownerKey);
      return null;
    }
  }

  /// [live] failed: what is left is the take it went on from, if any.
  void _loseLive(_Live live, Object ownerKey) {
    _drop(live);
    _previewText = live.before;
    _refuse(ownerKey, const RecordRefusal.failed(), switch (live.onto) {
      final onto? => _refreshed(
        _preview(
          ownerKey,
          onto,
          offersViewOnce: _rules.offersViewOnce(ownerKey, live.kind),
        ),
      ),
      null => RecordPhase.idle(kind: live.kind),
    });
  }

  /// The preview of [take], which [live] ended into, with what was said in it.
  RecordPhase$Preview _previewOf(
    LiveRecording recording,
    RecordedTake take,
    _Live live,
  ) {
    _previewText = live.textOf(take);
    live.endText(take);
    return _preview(
      recording.ownerKey,
      live.written(take).withViewOnce(viewOnce: recording.viewOnce),
      offersViewOnce: recording.offersViewOnce,
    );
  }

  /// [preview] with the words that came meanwhile.
  RecordPhase$Preview _refreshed(RecordPhase$Preview preview) =>
      switch (_previewText) {
        final text? => _preview(
          preview.ownerKey,
          preview.take.withTranscript(text.state.text),
          offersViewOnce: preview.offersViewOnce,
          playback: preview.playback,
        ),
        null => preview,
      };

  @override
  void send() {
    if (_dropsStarting()) return;
    final before = _phase.value;
    final recording = _recording;
    if (recording == null && before is! RecordPhase$Preview) return;
    if (recording != null && _dropsShort(recording)) return;
    final ownerKey = before.ownerKey!;
    switch (_rules.maySend(ownerKey, before.kind)) {
      case RecordSendAnswer$No():
        return;
      case RecordSendAnswer$Send():
        unawaited(_finish(before));
      case RecordSendAnswer$Wait(:final decision):
        unawaited(_finish(before, decision));
    }
  }

  Future<void> _finish(RecordPhase before, [Future<bool>? decision]) async {
    final turn = ++_turn;
    final ownerKey = before.ownerKey!;
    final live = _live;
    // Asked for now, so that the recorder stops before anyone is told.
    final taking = live == null ? null : _takeOf(turn, live, ownerKey);
    final recording = _recording;
    live?.viewOnce = recording?.viewOnce ?? false;
    _go(RecordPhase.finishing(ownerKey: ownerKey, kind: before.kind));
    final RecordPhase$Preview preview;
    if (before is RecordPhase$Preview) {
      preview = before;
    } else {
      final take = await taking;
      if (take == null) return;
      preview = _previewOf(recording!, take, live!);
      _live = null;
    }
    final whole = preview.take;
    final leaving = _leavingTake = _LeavingTake(ownerKey, whole, live?.onto);
    final sent = await _handOver(
      turn,
      ownerKey,
      whole.withTranscript(null),
      decision,
    );
    if (_isStale(turn)) {
      return _endLeaving(leaving, isOver: sent != null, sentPath: sent?.path);
    }
    _leavingTake = null;
    if (sent == null) {
      final back = _refreshed(preview);
      _keep(ownerKey, back.take, live?.onto);
      return _go(back);
    }
    _forget(ownerKey, whole.kind, [
      if (whole.path != sent.path) whole.path,
      if (live?.onto case final onto? when onto.path != whole.path) onto.path,
    ]);
    _idle(whole.kind, RecordCue.sent);
  }

  /// Settles [leaving] once the host answered after the session was disposed,
  /// which has kept it by then where the platform does. It [isOver] when it was
  /// taken, with the file at [sentPath].
  void _endLeaving(
    _LeavingTake leaving, {
    required bool isOver,
    String? sentPath,
  }) {
    if (!isOver && _policy.keepsTakes) return;
    final _LeavingTake(:ownerKey, :take, :onto) = leaving;
    _afterKeeping(() async {
      // Another session may have recorded for this owner since.
      final kept = await _store.read(ownerKey);
      if (kept?.path == take.path) await _store.delete(ownerKey);
      if (take.path != sentPath) await _delete(take.kind, take.path);
      await _deleteOld(onto, take);
    });
  }

  /// Gives [take] to the host, cut; what was given, or null when it was not
  /// taken.
  Future<RecordedTake?> _handOver(
    int turn,
    Object ownerKey,
    RecordedTake take,
    Future<bool>? decision,
  ) async {
    RecordedTake? cut;
    try {
      if (decision != null && !await decision) return null;
      if (_isStale(turn)) return null;
      cut = take.trim == null ? take : await _cut(take);
      if (!_isStale(turn) && await _sender.send(ownerKey, cut)) return cut;
    } on Object catch (error, stackTrace) {
      // Not taken, whatever the reason: the take is in its preview again.
      _report(
        RecordOp.notSent,
        error,
        stackTrace,
        level: MpxEventLevel.warning,
      );
    }
    if (cut != null && cut.path != take.path) {
      unawaited(_delete(cut.kind, cut.path));
    }
    return null;
  }

  Future<RecordedTake> _cut(RecordedTake take) async {
    final outputPath = _createPath(take.kind);
    return switch (take.kind) {
      RecordKind.voice => VoiceTakeSource.takeOf(
        await _voice.cut(take, outputPath: outputPath),
        viewOnce: take.viewOnce,
      ),
      RecordKind.round => await _round!.cut(take, outputPath: outputPath),
    };
  }

  @override
  void cancel() {
    final before = _phase.value;
    switch (before) {
      case RecordPhase$Finishing() when _waiting != null:
        _takeBack(_waiting!);
      case RecordPhase$Idle() ||
          RecordPhase$Finishing() ||
          RecordPhase$Refused():
        return;
      case RecordPhase$Starting() ||
          RecordPhase$RecordingHeld() ||
          RecordPhase$RecordingLocked() ||
          RecordPhase$Paused() ||
          RecordPhase$DictatingHeld() ||
          RecordPhase$DictatingLocked() ||
          RecordPhase$DictationPaused():
        if (_dictating != null) return _dropDictation(RecordCue.cancelled);
        final live = _live;
        _drop(live);
        live?.before?.drop();
        _forget(before.ownerKey!, before.kind, [?live?.onto?.path]);
        _idle(before.kind, RecordCue.cancelled);
      case RecordPhase$Preview(:final take):
        _forget(before.ownerKey, take.kind, [take.path]);
        _idle(before.kind, RecordCue.previewDeleted);
    }
  }

  /// Throws away what [live] records. Not the take it went on from.
  void _drop(_Live? live) {
    if (live == null) return;
    // What it says of its end is no news.
    if (identical(live, _live)) _live = null;
    live.transcript?.drop();
    unawaited(live.source.cancel());
    // One that was finished already left a file.
    unawaited(
      live.ending?.then<void>((take) {
        if (take.path != live.onto?.path) return _delete(take.kind, take.path);
      }, onError: (Object _) {}),
    );
  }

  LiveRecording? get _recording => switch (_phase.value) {
    RecordPhase$RecordingHeld(:final recording) ||
    RecordPhase$RecordingLocked(:final recording) ||
    RecordPhase$Paused(:final recording) => recording,
    RecordPhase() => null,
  };

  bool _dropsStarting() {
    final before = _phase.value;
    if (before is! RecordPhase$Starting) return false;
    if (_dictating != null) {
      _dropDictation(RecordCue.tooShort);
      return true;
    }
    _drop(_live);
    _idle(before.kind, RecordCue.tooShort);
    return true;
  }

  bool _dropsShort(LiveRecording recording) {
    final live = _live;
    // What goes on from a take was long enough once.
    if (recording.elapsed >= _limits(recording.kind).shortest ||
        live?.onto != null) {
      return false;
    }
    _drop(live);
    _forget(recording.ownerKey, recording.kind, const []);
    _idle(recording.kind, RecordCue.tooShort);
    return true;
  }

  // --- Speech ---

  bool _transcribes(Object ownerKey) =>
      _speech?.transcribesFor(ownerKey, _policy.speech) ?? false;

  /// A text for [ownerKey] that the phase shows as it grows.
  SpeechText _write(
    Object ownerKey, {
    SpokenText before = const SpokenText(),
    Duration at = Duration.zero,
    SpeechText? following,
    RecordTrim? kept,
  }) {
    final text = SpeechText(
      _speech!,
      ownerKey,
      policy: _policy.speech,
      before: before,
      at: at,
      following: following,
      kept: kept,
    );
    return text..addListener(() => _onText(text));
  }

  void _onText(SpeechText text) {
    if (_waiting case final waiting? when identical(text, waiting.text)) {
      return _go(waiting.phase);
    }
    if (identical(text, _dictating?.text)) return _onDictation(_dictating!);
    switch (_phase.value) {
      case RecordPhase$RecordingLocked(:final recording)
          when identical(text, _live?.transcript):
        _go(
          RecordPhase.recordingLocked(recording.copyWith(speech: text.state)),
        );
      case RecordPhase$Paused(:final recording)
          when text.isLive && identical(text, _live?.transcript):
        _go(RecordPhase.paused(recording.copyWith(speech: text.state)));
      case final RecordPhase$Preview preview when identical(text, _previewText):
        _change(preview, preview.take.withTranscript(text.state.text));
      case RecordPhase():
        break;
    }
  }

  @override
  void pickLanguage(SpokenLanguage? language) =>
      (_waiting?.text ?? _dictating?.text ?? _live?.transcript ?? _previewText)
          ?.pickLanguage(language);

  LiveDictation? get _dictated => switch (_phase.value) {
    RecordPhase$DictatingHeld(:final dictation) ||
    RecordPhase$DictatingLocked(:final dictation) ||
    RecordPhase$DictationPaused(:final dictation) => dictation,
    RecordPhase() => null,
  };

  @override
  RecordDictationOffer dictationFor(Object ownerKey) => switch (_speech) {
    final speech? when _dictation != null => speech.offerFor(
      ownerKey,
      _policy.speech,
    ),
    _ => RecordDictationOffer.none,
  };

  @override
  Listenable? get dictationChanges => _speech?.changes;

  @override
  bool dictate(Object ownerKey) {
    final before = _phase.value;
    if (_disposed ||
        _dictating != null ||
        before.kind != RecordKind.voice ||
        dictationFor(ownerKey) == RecordDictationOffer.none) {
      return false;
    }
    switch (before) {
      case RecordPhase$Idle():
        _locks = _policy.speech.locksDictation;
        final dictating = _dictating = _listen(ownerKey);
        final turn = ++_turn;
        _go(
          RecordPhase.starting(
            ownerKey: ownerKey,
            kind: before.kind,
            isLocked: _locks,
          ),
        );
        unawaited(_startDictation(turn, dictating));
        return true;
      case RecordPhase$Starting() || RecordPhase$RecordingHeld()
          when before.ownerKey == ownerKey:
        _drop(_live);
        final dictating = _dictating = _listen(ownerKey);
        final turn = ++_turn;
        _go(
          RecordPhase.dictatingLocked(
            LiveDictation(ownerKey: ownerKey, speech: dictating.text.state),
          ),
          RecordCue.started,
        );
        unawaited(_startDictation(turn, dictating));
        return true;
      case RecordPhase():
        return false;
    }
  }

  _Dictating _listen(Object ownerKey) {
    final dictating = _Dictating(ownerKey, _write(ownerKey));
    dictating.source = _dictation!.create((block) => dictating.text.hear(block))
      ..addListener(() => _onDictation(dictating));
    return dictating;
  }

  Future<void> _startDictation(int turn, _Dictating dictating) async {
    final _Dictating(:ownerKey, :source) = dictating;
    final RecordRefusal refusal;
    try {
      switch (await _access(turn, RecordKind.voice)) {
        case _Access.granted:
          if (_isStale(turn)) return;
          _step(RecordStartStep.opening);
          if (_isStale(turn)) return;
          await _openFor(source);
          if (_isStale(turn)) return;
          dictating.text.goLive();
          if (_phase.value is RecordPhase$Starting) {
            final dictation = LiveDictation(
              ownerKey: ownerKey,
              speech: dictating.text.state,
            );
            _go(
              _locks
                  ? RecordPhase.dictatingLocked(dictation)
                  : RecordPhase.dictatingHeld(dictation),
              RecordCue.started,
            );
          }
          return _onDictation(dictating);
        case _Access.startAgain:
          if (!_isStale(turn)) _dropDictation();
          return;
        case _Access.denied:
          refusal = const RecordRefusal.permission();
      }
    } on Object catch (error, stackTrace) {
      if (!_isStale(turn)) {
        dictating.drop();
        _refuse(
          ownerKey,
          _reasonOf(error, stackTrace),
          const RecordPhase.idle(),
        );
      }
      return;
    }
    if (_isStale(turn)) return;
    dictating.drop();
    _refuse(ownerKey, refusal, const RecordPhase.idle());
  }

  /// Opens the microphone of [source] once those before it are free.
  Future<void> _openFor(DictationSource source) {
    final before = [
      if (_lastDictation case final last? when last != source) last.freed,
      ?_last?.source.freed,
    ];
    _lastDictation = source;
    return source.open(after: Future.wait(before));
  }

  /// Follows the microphone and the recogniser of [dictating].
  void _onDictation(_Dictating dictating) {
    final dictation = _dictated;
    if (_disposed || dictation == null || !identical(dictating, _dictating)) {
      return;
    }
    final _Dictating(:source, :text, :ownerKey) = dictating;
    final now = dictation.copyWith(
      speech: text.state,
      elapsed: source.elapsed,
      level: source.level,
    );
    if (text.failure case final reason?) {
      // It may stand still with its text already.
      if (_phase.value is RecordPhase$DictationPaused && !_keepsText) return;
      return _failDictation(dictating, reason);
    }
    dictating.watch(
      _phase.value is RecordPhase$DictationPaused
          ? null
          : _policy.speech.silenceEnds,
      onSilence: _keepsText ? keepText : pause,
    );
    switch (_phase.value) {
      case RecordPhase$DictatingHeld() || RecordPhase$DictatingLocked()
          when source.isLost:
        _turn++;
        unawaited(source.freed.whenComplete(text.pause));
        _go(RecordPhase.dictationPaused(now), RecordCue.paused);
      case RecordPhase$DictatingHeld():
        _go(RecordPhase.dictatingHeld(now));
      case RecordPhase$DictatingLocked():
        _go(RecordPhase.dictatingLocked(now));
      case RecordPhase():
        _go(RecordPhase.dictationPaused(now.copyWith(level: 0)));
    }
  }

  bool get _keepsText => _policy.speech.keepsText;

  /// The recogniser of [dictating] gave up for [reason]: what was said goes to
  /// the field, or stands still where none may.
  void _failDictation(_Dictating dictating, SpeechFailure reason) {
    final _Dictating(:ownerKey, :text) = dictating;
    dictating.drop();
    final said = text.state;
    _waiting = null;
    if (_keepsText || said.text.isEmpty) {
      _keepText(ownerKey, said.text);
      return _refuse(
        ownerKey,
        RecordRefusal.speech(reason),
        const RecordPhase.idle(),
      );
    }
    _refuse(ownerKey, RecordRefusal.speech(reason), _standing(dictating, said));
    _dictating = dictating;
  }

  RecordPhase _standing(_Dictating dictating, LiveSpeech said) =>
      RecordPhase.dictationPaused(
        LiveDictation(
          ownerKey: dictating.ownerKey,
          speech: said,
          elapsed: dictating.source.elapsed,
        ),
      );

  void _pauseDictation() {
    final dictation = _dictated;
    if (dictation == null || _phase.value is RecordPhase$DictationPaused) {
      return;
    }
    _turn++;
    final _Dictating(:source, :text) = _dictating!..watch(null);
    unawaited(source.close().whenComplete(text.pause));
    _go(
      RecordPhase.dictationPaused(dictation.copyWith(level: 0)),
      RecordCue.paused,
    );
  }

  void _resumeDictation() {
    final dictating = _dictating!;
    final turn = ++_turn;
    final said = dictating.text;
    if (said.isOver) {
      // What it heard stays; the recogniser is asked anew for what comes.
      dictating.text = _write(
        dictating.ownerKey,
        before: said.state.text,
        at: dictating.source.elapsed,
        following: said,
      )..goLive();
    }
    _go(
      RecordPhase.dictatingLocked(
        _dictated!.copyWith(speech: dictating.text.state),
      ),
    );
    unawaited(() async {
      try {
        await _openFor(dictating.source);
      } on Object catch (error, stackTrace) {
        if (_isStale(turn)) return;
        final still = RecordPhase.dictationPaused(_dictated!);
        _refuse(dictating.ownerKey, _reasonOf(error, stackTrace), still);
        _dictating = dictating;
        return;
      }
      if (_isStale(turn)) return;
      _go(_phase.value, RecordCue.resumed);
      _onDictation(dictating);
    }());
  }

  /// Throws the dictation away.
  void _dropDictation([RecordCue? cue]) {
    _dictating?.drop();
    _idle(RecordKind.voice, cue);
  }

  @override
  void keepText() => _endText(sends: false);

  @override
  void sendText() => _endText(sends: true);

  @override
  void skipLastWords() => _waiting?.text.skip();

  void _endText({required bool sends}) {
    if (_phase.value case final RecordPhase$Preview preview) {
      return _endPreview(preview, sends: sends);
    }
    final dictating = _dictating;
    if (dictating == null || _dropsStarting() || _dictated == null) return;
    if (!sends && !_keepsText) return _dropDictation(RecordCue.cancelled);
    _endDictation(dictating, sends: sends);
  }

  /// Ends [dictating], and waits for its last words. Where its text goes once
  /// they are there depends on who is still there by then.
  void _endDictation(
    _Dictating dictating, {
    required bool sends,
    bool isLeft = false,
  }) {
    final _Dictating(:ownerKey, :source, :text) = dictating..watch(null);
    final closing = source.close();
    final waiting = _Waiting(ownerKey, text, sends: sends);
    if (isLeft) {
      _idle(RecordKind.voice);
      _leaveWaiting(waiting);
    } else {
      waiting.turn = ++_turn;
      _waiting = waiting;
      _go(waiting.phase);
    }
    unawaited(
      () async {
        await closing;
        text.endSound();
        await text.finished;
        if (waiting.isLeft) return _deliver(waiting);
        if (_isStale(waiting.turn)) return;
        _waiting = null;
        await _finishDictation(dictating, waiting);
      }().whenComplete(waiting.end),
    );
  }

  Future<void> _finishDictation(_Dictating dictating, _Waiting waiting) async {
    final _Waiting(:ownerKey, :text, :sends, :turn) = waiting;
    final said = text.state;
    if (waiting.failure case final reason?) {
      return _failDictation(dictating, reason);
    }
    if (said.text.isEmpty) return _idle(RecordKind.voice, RecordCue.tooShort);
    if (!sends) {
      _keepText(ownerKey, said.text);
      return _idle(RecordKind.voice, RecordCue.stopped);
    }
    _go(RecordPhase.finishing(ownerKey: ownerKey, kind: RecordKind.voice));
    final isSent = await _sendText(ownerKey, said.text);
    if (_isStale(turn)) return;
    if (isSent) return _idle(RecordKind.voice, RecordCue.sent);
    _go(_standing(dictating, said));
  }

  /// Puts what was said in the take of [preview] in its place, and drops the
  /// take.
  void _endPreview(RecordPhase$Preview preview, {required bool sends}) {
    final RecordPhase$Preview(:ownerKey, :take, :awaitsWords) = preview;
    final text = _previewText;
    if (_speech == null || !sends && !_keepsText) return;
    if (!awaitsWords || text == null) {
      if (take.keptTranscript?.isEmpty ?? true) return;
      _turn++;
      unawaited(_finishPreview(preview, sends: sends));
      return;
    }
    final waiting = _waiting = _Waiting(
      ownerKey,
      text,
      sends: sends,
      preview: preview,
    )..turn = ++_turn;
    _go(waiting.phase);
    unawaited(
      () async {
        await text.finished;
        if (waiting.isLeft) return _deliver(waiting);
        if (_isStale(waiting.turn)) return;
        _waiting = null;
        final last = _refreshed(preview);
        if (waiting.failure case final reason?) {
          return _refuse(ownerKey, RecordRefusal.speech(reason), last);
        }
        if (last.take.keptTranscript!.isEmpty) return _go(last);
        await _finishPreview(last, sends: sends);
      }().whenComplete(waiting.end),
    );
  }

  Future<void> _finishPreview(
    RecordPhase$Preview preview, {
    required bool sends,
  }) async {
    final turn = _turn;
    final RecordPhase$Preview(:ownerKey, :take) = preview;
    final text = take.keptTranscript!;
    if (!sends) {
      _keepText(ownerKey, text);
      _forget(ownerKey, take.kind, [take.path]);
      return _idle(take.kind, RecordCue.stopped);
    }
    _go(RecordPhase.finishing(ownerKey: ownerKey, kind: take.kind));
    final leaving = _leavingTake = _LeavingTake(ownerKey, take, null);
    final isSent = await _sendText(ownerKey, text);
    if (_isStale(turn)) return _endLeaving(leaving, isOver: isSent);
    _leavingTake = null;
    if (!isSent) {
      _keep(ownerKey, take, null);
      return _go(preview);
    }
    _forget(ownerKey, take.kind, [take.path]);
    _idle(take.kind, RecordCue.sent);
  }

  /// The person waits no more, and wants the text not to go: a dictation is
  /// gone, and a take is in its preview with its words still to come.
  void _takeBack(_Waiting waiting) {
    if (waiting.preview case final preview?) {
      _turn++;
      _waiting = null;
      _go(_refreshed(preview));
    } else {
      _dropDictation(RecordCue.cancelled);
    }
  }

  void _keepText(Object ownerKey, SpokenText text) {
    if (!text.isEmpty) _speech!.sink.keep(ownerKey, text.text);
  }

  Future<bool> _sendText(Object ownerKey, SpokenText text) async {
    try {
      return await _speech!.sink.send(ownerKey, text.text);
    } on Object catch (error, stackTrace) {
      _report(
        RecordOp.notSent,
        error,
        stackTrace,
        level: MpxEventLevel.warning,
        isText: true,
      );
      return false;
    }
  }

  /// The owner is away: the text goes to its field, where one may, and the
  /// session is free.
  void _leaveDictation() => _keepsText
      ? _endDictation(_dictating!, sends: false, isLeft: true)
      : _dropDictation();

  /// Lets [waiting] wait on without a phase.
  void _leaveWaiting(_Waiting waiting) {
    waiting.isLeft = true;
    _leftWaiting.add(waiting);
    _afterLeaving(waiting.ended);
  }

  void _afterLeaving(Future<void> work) =>
      _leaving = Future.wait([_leaving, work]);

  /// Ends [waiting], whose owner left. What was to be sent and cannot be goes
  /// to the field or stays in the kept take.
  Future<void> _deliver(_Waiting waiting) async {
    _leftWaiting.remove(waiting);
    final _Waiting(:ownerKey, :text, :sends, :preview) = waiting;
    final said = waiting.said.text;
    try {
      final isSent =
          sends &&
          !_disposed &&
          waiting.failure == null &&
          !said.isEmpty &&
          await _sendText(ownerKey, said);
      if (preview == null) {
        if (!isSent) _keepText(ownerKey, said);
        return;
      }
      if (!sends) _keepText(ownerKey, said);
      final take = preview.take.withTranscript(text.state.text);
      final isOver = isSent || !sends && !said.isEmpty;
      if (!isOver) _rewrite(ownerKey, take);
      _endLeaving(_LeavingTake(ownerKey, take, null), isOver: isOver);
    } on Object catch (error, stackTrace) {
      _report(RecordOp.notKept, error, stackTrace, isText: true);
    }
  }

  /// [take] is in the store for [ownerKey], and the last words of [text] are
  /// put there when they come.
  void _leaveText(Object ownerKey, RecordedTake take, SpeechText? text) {
    if (text == null || text.isOver) return;
    if (_disposed || !_policy.keepsTakes) return text.drop();
    _leftTexts[take.path] = text;
    _afterLeaving(
      text.finished.then((_) {
        // In the preview again, it is kept with every word.
        if (!identical(_leftTexts[take.path], text)) return;
        _leftTexts.remove(take.path);
        _rewrite(ownerKey, take.withTranscript(text.state.text));
      }),
    );
  }

  /// Writes [take] again, unless the store has another or none by now.
  void _rewrite(Object ownerKey, RecordedTake take) => _afterKeeping(() async {
    if (!_policy.keepsTakes) return;
    final kept = await _store.read(ownerKey);
    if (kept?.path == take.path) await _store.write(ownerKey, take);
  });

  // --- Idle and preview ---

  @override
  void switchKind(Object ownerKey, RecordKind kind) {
    final before = _phase.value;
    if (_disposed || before is! RecordPhase$Idle || before.kind == kind) return;
    _afterKeeping(() => _store.writeKind(ownerKey, kind));
    _idle(kind, RecordCue.kindSwitched);
  }

  @override
  void trim(RecordTrim? range, {bool settled = true}) {
    final preview = _phase.value;
    if (preview is! RecordPhase$Preview) return;
    final RecordPhase$Preview(:take, :trimRules) = preview;
    if (trimRules == null) return;
    final end = take.trim?.end ?? take.duration;
    final cut = take.withTrim(
      range == null
          ? null
          : trimRules.fit(range, take.duration, keepsEnd: range.end == end),
    );
    _heard?.trim(cut, settled: settled);
    _change(preview, cut, keeps: settled);
  }

  @override
  void playPreview() => _toHeard((heard) => heard.play());

  @override
  void pausePreview() => _toHeard((heard) => heard.pause());

  @override
  void seekPreview(Duration position, {bool settled = true}) =>
      _toHeard((heard) => heard.seek(position, settled: settled));

  @override
  void setViewOnce({required bool viewOnce}) {
    switch (_phase.value) {
      case RecordPhase$RecordingLocked(:final recording)
          when recording.offersViewOnce:
        _go(
          RecordPhase.recordingLocked(recording.copyWith(viewOnce: viewOnce)),
        );
      case RecordPhase$Paused(:final recording) when recording.offersViewOnce:
        _go(RecordPhase.paused(recording.copyWith(viewOnce: viewOnce)));
      case final RecordPhase$Preview preview when preview.offersViewOnce:
        _change(preview, preview.take.withViewOnce(viewOnce: viewOnce));
      case RecordPhase():
        break;
    }
  }

  /// The preview has [take] now, which is stored too when it [keeps].
  void _change(
    RecordPhase$Preview preview,
    RecordedTake take, {
    bool keeps = true,
  }) {
    if (_disposed) return;
    if (keeps) _keep(preview.ownerKey, take, null);
    _go(
      _preview(preview.ownerKey, take, offersViewOnce: preview.offersViewOnce),
    );
  }

  @override
  Future<void> restore(Object ownerKey) async {
    if (_disposed || _phase.value is! RecordPhase$Idle) return;
    final turn = ++_turn;
    // The take of an owner that just left may still be on its way.
    await _keeping;
    if (_isStale(turn)) return;
    for (final waiting in _leftWaiting) {
      if (waiting.preview == null || waiting.ownerKey != ownerKey) continue;
      // Its text is still on its way: that is where the owner comes back to.
      _leftWaiting.remove(waiting);
      _previewText = waiting.text;
      _waiting = waiting
        ..isLeft = false
        ..turn = ++_turn;
      return _go(waiting.phase);
    }
    final kind = await _store.readKind(ownerKey);
    final take = await _store.read(ownerKey);
    if (_isStale(turn)) return;
    if (take == null) return _idle(kind ?? _phase.value.kind);
    _previewText = _leftTexts.remove(take.path);
    _go(
      _preview(
        ownerKey,
        take,
        offersViewOnce: _rules.offersViewOnce(ownerKey, take.kind),
      ),
    );
  }

  @override
  RecordLeave leave(Object ownerKey, {bool mayAsk = true}) {
    final before = _phase.value;
    if (_disposed || before.ownerKey != ownerKey) return RecordLeave.mayLeave;
    final RecordLeave answer;
    switch (before) {
      case RecordPhase$Finishing() when _waiting != null:
        final waiting = _waiting!;
        _leaveWaiting(waiting);
        _previewText = null;
        if (waiting.preview case final preview?) {
          _keep(ownerKey, _written(preview.take, waiting.text), null);
        }
        _idle(before.kind);
        return RecordLeave.mayLeave;
      case RecordPhase$Idle() ||
          RecordPhase$Finishing() ||
          RecordPhase$Refused():
        return RecordLeave.mayLeave;
      case RecordPhase$Starting():
        cancel();
        return RecordLeave.mayLeave;
      case RecordPhase$RecordingHeld():
        answer = _policy.leavingHeld;
      case RecordPhase$RecordingLocked():
        answer = _policy.leavingLocked;
      case RecordPhase$Paused() || RecordPhase$Preview():
        answer = _policy.leavingStill;
      case RecordPhase$DictatingHeld() ||
          RecordPhase$DictatingLocked() ||
          RecordPhase$DictationPaused():
        _leaveDictation();
        return RecordLeave.mayLeave;
    }
    if (mayAsk && answer != RecordLeave.mayLeave) return answer;
    if (!_policy.keepsTakes) {
      cancel();
    } else if (before is RecordPhase$Preview) {
      _keep(ownerKey, before.take, null);
      _leaveText(ownerKey, before.take, _previewText);
      _previewText = null;
      _idle(before.kind);
    } else if (_recording case final recording? when !_dropsShort(recording)) {
      _keepLive(_live!..viewOnce = recording.viewOnce, ownerKey);
      _live = null;
      _idle(before.kind);
    }
    return RecordLeave.mayLeave;
  }

  static RecordedTake _written(RecordedTake take, SpeechText text) =>
      take.withTranscript(text.state.text);

  // --- The store and the files ---

  /// Runs [work] after what was asked before. Its failure loses that one
  /// piece of work and nothing else.
  void _afterKeeping(Future<void> Function() work) {
    _keeping = _keeping
        .then((_) => work())
        .then(
          (_) {},
          onError: (Object error, StackTrace stackTrace) =>
              _report(RecordOp.notKept, error, stackTrace),
        );
  }

  /// Finishes [live] and keeps its take, which no preview will show.
  void _keepLive(_Live live, Object ownerKey) {
    final taking = live.end();
    _afterKeeping(() async {
      final whole = await taking;
      final take = live.written(whole).withViewOnce(viewOnce: live.viewOnce);
      final text = live.textOf(whole);
      live.endText(whole);
      await _store.write(ownerKey, take);
      await _deleteOld(live.onto, take);
      _leaveText(ownerKey, take, text);
    });
  }

  /// Keeps [take] for [ownerKey] where the platform does. The file of [old],
  /// which it went on from, is of no use any more.
  void _keep(Object ownerKey, RecordedTake take, RecordedTake? old) =>
      _afterKeeping(() async {
        if (_policy.keepsTakes) await _store.write(ownerKey, take);
        await _deleteOld(old, take);
      });

  Future<void> _deleteOld(RecordedTake? old, RecordedTake take) async {
    if (old != null && old.path != take.path) {
      await _delete(old.kind, old.path);
    }
  }

  /// Forgets the take of [ownerKey], and deletes the files of [kind] at
  /// [paths].
  void _forget(Object ownerKey, RecordKind kind, List<String> paths) =>
      _afterKeeping(() async {
        await _store.delete(ownerKey);
        for (final path in paths) {
          await _delete(kind, path);
        }
      });

  Future<void> _delete(RecordKind kind, String path) async {
    await _closing;
    return switch (kind) {
      RecordKind.voice => await _voice.delete(path),
      // One that was kept for a session without its recorder stays.
      RecordKind.round => await _round?.delete(path),
    };
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _turn++;
    _lifecycle?.removeListener(_onLifecycle);
    final live = _live;
    _live = null;
    // One its user has ended is no longer under way.
    final keepsLive = live?.ending != null && _policy.keepsTakes;
    if (keepsLive) {
      live!.viewOnce = _recording?.viewOnce ?? live.viewOnce;
      _keepLive(live, _phase.value.ownerKey!);
      live.dropText();
    } else {
      _drop(live);
      live?.before?.drop();
    }
    if (_leavingTake case _LeavingTake(
      :final ownerKey,
      :final take,
      :final onto,
    ) when _policy.keepsTakes) {
      _keep(ownerKey, take, onto);
    }
    // An end its user asked for goes where it can with the words there are.
    if (_waiting case final waiting?) {
      _leaveWaiting(waiting);
      _waiting = null;
      if (waiting.preview case final preview? when _policy.keepsTakes) {
        _keep(waiting.ownerKey, _written(preview.take, waiting.text), null);
      }
    } else {
      _previewText?.drop();
      _dictating?.drop();
    }
    _dictating = null;
    for (final text in [
      ..._leftTexts.values,
      for (final waiting in _leftWaiting) waiting.text,
    ]) {
      text.skip();
    }
    if (_phase.value case RecordPhase$Preview(
      :final take,
    ) when !_policy.keepsTakes) {
      _afterKeeping(() => _delete(take.kind, take.path));
    }
    _close(_heard);
    _heard = null;
    await (keepsLive ? live?.source.freed : live?.source.cancel());
    await _closing;
    await _lastDictation?.freed;
    await _leaving;
    await _keeping;
    await _cues.close();
  }
}

/// A take with the host, which has yet to say whether it takes it.
final class _LeavingTake {
  const _LeavingTake(this.ownerKey, this.take, this.onto);

  final Object ownerKey;
  final RecordedTake take;

  /// The take it went on from.
  final RecordedTake? onto;
}

enum _Access { granted, denied, startAgain }

/// The end of a text that waits for its last words.
final class _Waiting {
  _Waiting(this.ownerKey, this.text, {required this.sends, this.preview})
    : _knew = text.isOver;

  final Object ownerKey;
  final SpeechText text;

  /// Whether it is sent, and not put into the field.
  final bool sends;

  /// The preview whose text it is; null for a dictation.
  final RecordPhase$Preview? preview;

  /// Whether the text was over before, so that its failure is no news.
  final bool _knew;

  /// Why its last words did not come; null when they did, or when there are
  /// none to miss.
  SpeechFailure? get failure => switch (text.failure) {
    final reason? when !_knew && reason is! SpeechFailure$NoSpeech => reason,
    _ => null,
  };

  /// The turn of the session in which someone waits for it.
  int turn = 0;

  /// Whether its owner left, so that it waits without a phase.
  bool isLeft = false;

  final Completer<void> _ended = Completer<void>();

  /// Completes once its text is where it went.
  Future<void> get ended => _ended.future;

  void end() => _ended.complete();

  /// What goes: of a take, what its trim keeps.
  LiveSpeech get said {
    final state = text.state;
    return state.copyWith(text: state.text.within(preview?.take.trim));
  }

  RecordPhase get phase => RecordPhase.finishing(
    ownerKey: ownerKey,
    kind: preview?.kind ?? RecordKind.voice,
    speech: said,
  );
}

/// A dictation under way.
final class _Dictating {
  _Dictating(this.ownerKey, this.text);

  final Object ownerKey;
  late final DictationSource source;

  /// What is said in it.
  SpeechText text;

  Timer? _silence;
  Object? _heard;

  /// Calls [onSilence] once no new word came for [most]; null ends it. The
  /// recogniser has to listen for that.
  void watch(Duration? most, {void Function()? onSilence}) {
    final LiveSpeech(text: said, :stage) = text.state;
    if (most == null || stage is! LiveSpeechStage$Listening) {
      _silence?.cancel();
      _silence = null;
      return;
    }
    if (_silence != null && said == _heard) return;
    _heard = said;
    _silence?.cancel();
    _silence = Timer(most, () => onSilence?.call());
  }

  void drop() {
    watch(null);
    text.drop();
    unawaited(source.close());
  }
}

/// A recording and what the session made of it.
final class _Live {
  _Live(
    this.source, {
    required this.kind,
    this.onto,
    this.transcript,
    this.before,
  });

  final TakeSource source;
  final RecordKind kind;

  /// The take it goes on from.
  final RecordedTake? onto;

  /// What is said in it, that of [onto] included; null when it is not written
  /// down.
  final SpeechText? transcript;

  /// The text of [onto], while words may still come.
  final SpeechText? before;

  /// Where the text of [take], which this ended into, still grows. One that
  /// was not locked was never written down.
  SpeechText? textOf(RecordedTake take) {
    if (take.path == onto?.path) return before;
    return (transcript?.isLive ?? false) ? transcript : null;
  }

  /// [take], which this ended into, with what was said in it.
  RecordedTake written(RecordedTake take) => switch (textOf(take)) {
    final text? => take.withTranscript(text.state.text),
    null => take,
  };

  /// No more sound comes for the text of [take].
  void endText(RecordedTake take) {
    final transcript = this.transcript;
    if (transcript == null) return;
    identical(textOf(take), transcript)
        ? transcript.endSound()
        : transcript.drop();
  }

  /// Lets the recogniser go.
  void dropText() {
    transcript?.drop();
    before?.drop();
  }

  /// Whether its take is to be seen once, as it was when it ended.
  bool viewOnce = false;

  /// Whether the session records with it, not only waits for it.
  bool hasStarted = false;

  /// The finished take, once it was asked for.
  Future<RecordedTake>? ending;

  /// Finishes it, once. One that has not gone on yet is the take it goes on
  /// from.
  Future<RecordedTake> end() => ending ??= _end()..ignore();

  Future<RecordedTake> _end() async {
    if (onto case final onto? when !hasStarted) {
      await source.cancel();
      return onto;
    }
    return source.stop();
  }
}
