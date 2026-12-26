import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_capture/src/record/record_session_policy.dart';
import 'package:mpx_capture/src/voice/pcm_capture_hand.dart';
import 'package:mpx_capture/src/voice/voice_recorder.dart';
import 'package:mpx_core/mpx_core.dart';

/// The [RecordSession] over the recorders of this package. A host creates one
/// per app and hands it out as the contract's type.
///
/// It records voices. A round video is refused for now.
final class CaptureRecordSession implements RecordSession {
  /// Creates a session in idle.
  ///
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
    RecordRules rules = const RecordRules(),
    PlaybackLifecycleSource? lifecycle,
    Future<void> Function()? startSound,
  }) : _voice = voice,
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

  /// The work with the store and with files, in order.
  Future<void> _keeping = Future<void>.value();
  bool _disposed = false;

  @override
  ValueListenable<RecordPhase> get phase => _phase;

  @override
  Stream<RecordCue> get cues => _cues.stream;

  @override
  RecordSkinPolicy get skin => _policy.skin;

  void _go(RecordPhase phase, [RecordCue? cue]) {
    if (_disposed) return;
    _phase.value = phase;
    if (cue != null && !_disposed) _cues.add(cue);
  }

  void _idle(RecordKind kind, [RecordCue? cue]) {
    _turn++;
    _live = null;
    _go(RecordPhase.idle(kind: kind), cue);
  }

  bool _isStale(int turn) => _disposed || turn != _turn;

  /// Tells of a refusal, and goes on to [then] in the same turn.
  void _refuse(Object ownerKey, RecordRefusal reason, RecordPhase then) {
    _turn++;
    _live = null;
    _go(
      RecordPhase.refused(ownerKey: ownerKey, kind: then.kind, reason: reason),
      RecordCue.refused,
    );
    _go(then);
  }

  static RecordRefusal _reasonOf(Object error) => switch (error) {
    CaptureRefused(:final reason) => RecordRefusal.sound(reason),
    CapturePermissionDenied() => const RecordRefusal.permission(),
    _ => const RecordRefusal.failed(),
  };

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
    try {
      refusal = await _mayStart(ownerKey, kind);
      if (_isStale(turn)) return;
      if (refusal == null) {
        switch (await _access(turn)) {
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
        final live = _live = _record(kind, raised: raised);
        await live.recording.started;
        if (_isStale(turn)) return;
        final recording = LiveRecording(
          ownerKey: ownerKey,
          kind: kind,
          offersViewOnce: _rules.offersViewOnce(ownerKey, kind),
        );
        _go(
          _locks
              ? RecordPhase.recordingLocked(recording)
              : RecordPhase.recordingHeld(recording),
          raised ? RecordCue.raised : RecordCue.started,
        );
        return _follow(live);
      }
    } on Object catch (error) {
      refusal = _reasonOf(error);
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
      RecordKind.round => const RecordRefusal.failed(),
    };
  }

  Future<_Access> _access(int turn) async {
    switch (await _voice.access()) {
      case MicrophonePermission.granted:
        return _Access.granted;
      case MicrophonePermission.denied:
        return _Access.denied;
      case MicrophonePermission.undecided:
        if (_isStale(turn)) return _Access.startAgain;
        if (!await _voice.requestPermission()) return _Access.denied;
        return _policy.startsAfterPrompt ? _Access.granted : _Access.startAgain;
    }
  }

  _Live _record(RecordKind kind, {bool raised = false, RecordedTake? onto}) =>
      _Live(
        _voice.start(
          outputPath: _createPath(kind),
          onto: onto,
          // One started at the ear ends when the phone leaves it.
          claim: raised
              ? const SoundClaim(
                  SoundKind.voiceRecording,
                  output: SoundOutput.earpiece(),
                )
              : const SoundClaim(SoundKind.voiceRecording),
          opensAfter: raised && _policy.startSoundWhenRaised
              ? _startSound
              : null,
        ),
        kind: kind,
        onto: onto,
      );

  // --- While it records ---

  /// Follows the recorder from now on; the phase records.
  void _follow(_Live live) {
    live.hasStarted = true;
    final state = live.recording.state;
    void changed() {
      if (_disposed || live.ending != null || !identical(live, _live)) {
        return state.removeListener(changed);
      }
      _onRecorder(live, state.value);
    }

    state.addListener(changed);
    changed();
  }

  void _onRecorder(_Live live, VoiceRecordingState state) {
    switch (state.phase) {
      case VoiceRecordingPhase.recording:
        _tell(live, state);
      case VoiceRecordingPhase.paused:
        if (state.pause != VoicePause.asked) _end();
      case VoiceRecordingPhase.done:
        // It broke down.
        _loseLive(live, _phase.value.ownerKey!);
      case VoiceRecordingPhase.starting:
      case VoiceRecordingPhase.finishing:
        break;
    }
  }

  void _tell(_Live live, VoiceRecordingState state) {
    LiveRecording now(LiveRecording recording) => recording.copyWith(
      elapsed: state.elapsed,
      level: state.level,
      waveform: live.recording.waveform.peaks,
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
    final longest = _policy.longest;
    // A listener may have ended it.
    if (longest == null || state.elapsed < longest || live.ending != null) {
      return;
    }
    switch (_policy.atLongest) {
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
        _phase.value is RecordPhase$Starting ? cancel() : _end();
      case AppLifecycleState.resumed:
      case AppLifecycleState.inactive:
      case null:
        break;
    }
  }

  @override
  void lock() {
    switch (_phase.value) {
      case RecordPhase$Starting():
        _locks = true;
      case RecordPhase$RecordingHeld(:final recording):
        _go(RecordPhase.recordingLocked(recording), RecordCue.locked);
      case RecordPhase():
        break;
    }
  }

  @override
  void pause() {
    final live = _live;
    if (live == null) return;
    if (_phase.value
        case RecordPhase$RecordingHeld(:final recording) ||
            RecordPhase$RecordingLocked(:final recording)) {
      // One that goes on from a take has nothing of its own yet.
      if (live.ending != null || !live.hasStarted) return _end();
      _turn++;
      unawaited(live.recording.pause());
      _go(RecordPhase.paused(recording.copyWith(level: 0)), RecordCue.paused);
    }
  }

  @override
  void resume() {
    switch (_phase.value) {
      case RecordPhase$Paused(:final recording):
        final live = _live!;
        final turn = ++_turn;
        final before = _phase.value;
        _go(RecordPhase.recordingLocked(recording));
        unawaited(
          live.ending == null
              ? _goOn(turn, live, before)
              : _goOnFromEnding(turn, live, recording),
        );
      case final RecordPhase$Preview preview:
        _recordOn(preview);
      case RecordPhase():
        break;
    }
  }

  Future<void> _goOn(int turn, _Live live, RecordPhase before) async {
    try {
      await live.recording.resume();
    } on Object catch (error) {
      if (_isStale(turn)) return;
      _refuse(before.ownerKey!, _reasonOf(error), before);
      _live = live;
      return;
    }
    if (_isStale(turn)) return;
    _go(_phase.value, RecordCue.resumed);
    _onRecorder(live, live.recording.state.value);
  }

  /// Goes on from a stop whose take is not there yet.
  Future<void> _goOnFromEnding(
    int turn,
    _Live live,
    LiveRecording recording,
  ) async {
    final take = await _takeOf(turn, live, recording.ownerKey);
    if (take == null) return;
    _live = null;
    _keep(recording.ownerKey, take, live.onto);
    _recordOn(_previewOf(recording, take));
  }

  void _recordOn(RecordPhase$Preview preview) {
    final turn = ++_turn;
    final RecordPhase$Preview(:ownerKey, :take) = preview;
    final live = _live = _record(take.kind, onto: take);
    _go(
      RecordPhase.recordingLocked(
        LiveRecording(
          ownerKey: ownerKey,
          kind: take.kind,
          elapsed: take.keptDuration,
          waveform: take.waveform,
          offersViewOnce: preview.offersViewOnce,
          viewOnce: take.viewOnce,
        ),
      ),
    );
    unawaited(() async {
      try {
        await live.recording.started;
      } on Object catch (error) {
        if (!_isStale(turn)) _refuse(ownerKey, _reasonOf(error), preview);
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
    _go(RecordPhase.paused(recording.copyWith(level: 0)));
    unawaited(() async {
      final take = await taking;
      if (take == null) return;
      // View once may have changed since.
      final last = _recording ?? recording;
      _live = null;
      final preview = _previewOf(last, take);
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
    } on Object {
      if (_isStale(turn)) return null;
      _loseLive(live, ownerKey);
      return null;
    }
  }

  /// [live] failed: what is left is the take it went on from, if any.
  void _loseLive(_Live live, Object ownerKey) {
    _drop(live);
    _refuse(ownerKey, const RecordRefusal.failed(), switch (live.onto) {
      final onto? => RecordPhase.preview(
        ownerKey: ownerKey,
        take: onto,
        offersViewOnce: _rules.offersViewOnce(ownerKey, live.kind),
      ),
      null => RecordPhase.idle(kind: live.kind),
    });
  }

  RecordPhase$Preview _previewOf(LiveRecording recording, RecordedTake take) =>
      RecordPhase$Preview(
        ownerKey: recording.ownerKey,
        take: take.withViewOnce(viewOnce: recording.viewOnce),
        offersViewOnce: recording.offersViewOnce,
      );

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
    _go(RecordPhase.finishing(ownerKey: ownerKey, kind: before.kind));
    final RecordPhase$Preview preview;
    if (before is RecordPhase$Preview) {
      preview = before;
    } else {
      final take = await taking;
      if (take == null) return;
      _live = null;
      preview = _previewOf(recording!, take);
    }
    final whole = preview.take;
    final sent = await _handOver(turn, ownerKey, whole, decision);
    if (_isStale(turn)) return;
    if (sent == null) {
      _keep(ownerKey, whole, live?.onto);
      return _go(preview);
    }
    _forget(ownerKey, [
      if (whole.path != sent.path) whole.path,
      if (live?.onto case final onto? when onto.path != whole.path) onto.path,
    ]);
    _idle(whole.kind, RecordCue.sent);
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
      if (_isStale(turn)) return null;
      if (await _sender.send(ownerKey, cut)) return cut;
    } on Object {
      // Not taken, whatever the reason: the take is in its preview again.
    }
    if (cut != null && cut.path != take.path) {
      unawaited(_voice.delete(cut.path));
    }
    return null;
  }

  Future<RecordedTake> _cut(RecordedTake take) async {
    final output = await _voice.cut(take, outputPath: _createPath(take.kind));
    return _Live.takeFrom(output, take.kind, viewOnce: take.viewOnce);
  }

  @override
  void cancel() {
    final before = _phase.value;
    switch (before) {
      case RecordPhase$Idle() ||
          RecordPhase$Finishing() ||
          RecordPhase$Refused():
        return;
      case RecordPhase$Starting() ||
          RecordPhase$RecordingHeld() ||
          RecordPhase$RecordingLocked() ||
          RecordPhase$Paused():
        final live = _live;
        _drop(live);
        _forget(before.ownerKey!, [?live?.onto?.path]);
        _idle(before.kind, RecordCue.cancelled);
      case RecordPhase$Preview(:final take):
        _forget(before.ownerKey, [take.path]);
        _idle(before.kind, RecordCue.previewDeleted);
    }
  }

  /// Throws away what [live] records. Not the take it went on from.
  void _drop(_Live? live) {
    if (live == null) return;
    unawaited(live.recording.cancel());
    // One that was finished already left a file.
    unawaited(
      live.ending?.then<void>((take) {
        if (take.path != live.onto?.path) return _voice.delete(take.path);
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
    _drop(_live);
    _idle(before.kind, RecordCue.tooShort);
    return true;
  }

  bool _dropsShort(LiveRecording recording) {
    final live = _live;
    // What goes on from a take was long enough once.
    if (recording.elapsed >= _policy.shortest || live?.onto != null) {
      return false;
    }
    _drop(live);
    _forget(recording.ownerKey, const []);
    _idle(recording.kind, RecordCue.tooShort);
    return true;
  }

  // --- Idle and preview ---

  @override
  void switchKind(Object ownerKey, RecordKind kind) {
    final before = _phase.value;
    if (_disposed || before is! RecordPhase$Idle || before.kind == kind) return;
    _afterKeeping(() => _store.writeKind(ownerKey, kind));
    _idle(kind, RecordCue.kindSwitched);
  }

  @override
  void trim(RecordTrim? range) {
    if (_phase.value case final RecordPhase$Preview preview) {
      _change(preview, preview.take.withTrim(range));
    }
  }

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

  void _change(RecordPhase$Preview preview, RecordedTake take) {
    if (take == preview.take || _disposed) return;
    _keep(preview.ownerKey, take, null);
    _go(
      RecordPhase.preview(
        ownerKey: preview.ownerKey,
        take: take,
        offersViewOnce: preview.offersViewOnce,
        picture: preview.picture,
      ),
    );
  }

  @override
  Future<void> restore(Object ownerKey) async {
    if (_disposed || _phase.value is! RecordPhase$Idle) return;
    final turn = ++_turn;
    // The take of an owner that just left may still be on its way.
    await _keeping;
    if (_isStale(turn)) return;
    final kind = await _store.readKind(ownerKey);
    final take = await _store.read(ownerKey);
    if (_isStale(turn)) return;
    if (take == null) return _idle(kind ?? _phase.value.kind);
    _go(
      RecordPhase.preview(
        ownerKey: ownerKey,
        take: take,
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
    }
    if (mayAsk && answer != RecordLeave.mayLeave) return answer;
    if (!_policy.keepsTakes) {
      cancel();
    } else if (before is RecordPhase$Preview) {
      _keep(ownerKey, before.take, null);
      _idle(before.kind);
    } else if (_recording case final recording? when !_dropsShort(recording)) {
      final live = _live!;
      final taking = live.end();
      _afterKeeping(() async {
        final take = _previewOf(recording, await taking).take;
        await _store.write(ownerKey, take);
        await _deleteOld(live.onto, take);
      });
      _idle(before.kind);
    }
    return RecordLeave.mayLeave;
  }

  // --- The store and the files ---

  /// Runs [work] after what was asked before. Its failure loses that one
  /// piece of work and nothing else.
  void _afterKeeping(Future<void> Function() work) {
    _keeping = _keeping
        .then((_) => work())
        .then((_) {}, onError: (Object _) {});
  }

  /// Keeps [take] for [ownerKey] where the platform does. The file of [old],
  /// which it went on from, is of no use any more.
  void _keep(Object ownerKey, RecordedTake take, RecordedTake? old) =>
      _afterKeeping(() async {
        if (_policy.keepsTakes) await _store.write(ownerKey, take);
        await _deleteOld(old, take);
      });

  Future<void> _deleteOld(RecordedTake? old, RecordedTake take) async {
    if (old != null && old.path != take.path) await _voice.delete(old.path);
  }

  /// Forgets the take of [ownerKey], and deletes the files at [paths].
  void _forget(Object ownerKey, List<String> paths) => _afterKeeping(() async {
    await _store.delete(ownerKey);
    for (final path in paths) {
      await _voice.delete(path);
    }
  });

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _turn++;
    _lifecycle?.removeListener(_onLifecycle);
    final live = _live;
    _live = null;
    _drop(live);
    if (_phase.value case RecordPhase$Preview(
      :final take,
    ) when !_policy.keepsTakes) {
      _afterKeeping(() => _voice.delete(take.path));
    }
    await live?.recording.cancel();
    await _keeping;
    await _cues.close();
  }
}

enum _Access { granted, denied, startAgain }

/// A recording and what the session made of it.
final class _Live {
  _Live(this.recording, {required this.kind, this.onto});

  final VoiceRecording recording;
  final RecordKind kind;

  /// The take it goes on from.
  final RecordedTake? onto;

  /// Whether the session records with it, not only waits for it.
  bool hasStarted = false;

  /// The finished take, once it was asked for.
  Future<RecordedTake>? ending;

  /// Finishes it, once. One that has not gone on yet is the take it goes on
  /// from.
  Future<RecordedTake> end() => ending ??= _end()..ignore();

  Future<RecordedTake> _end() async {
    if (onto case final onto? when !hasStarted) {
      await recording.cancel();
      return onto;
    }
    return takeFrom(await recording.stop(), kind);
  }

  static RecordedTake takeFrom(
    VoiceOutput output,
    RecordKind kind, {
    bool viewOnce = false,
  }) => RecordedTake(
    path: output.path,
    kind: kind,
    duration: output.duration,
    waveform: output.waveform.peaks,
    viewOnce: viewOnce,
  );
}
