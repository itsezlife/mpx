import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/recording/record_phase.dart';
import 'package:mpx_core/src/recording/record_picture.dart';
import 'package:mpx_core/src/recording/record_seams.dart';
import 'package:mpx_core/src/recording/record_session.dart';
import 'package:mpx_core/src/recording/record_skin_policy.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';
import 'package:mpx_core/src/recording/testing/fake_record_sender.dart';
import 'package:mpx_core/src/recording/testing/fake_record_take_store.dart';

/// A [RecordSession] without a recorder: no microphone, no file, no clock.
///
/// It moves through the phases as the contract says. A test lets time pass
/// with [record] and says what goes wrong with [refuseNext].
final class FakeRecordSession implements RecordSession {
  /// Creates a session in idle.
  FakeRecordSession({
    RecordTakeStore? store,
    RecordSender? sender,
    this.rules = const RecordRules(),
    this.skin = const RecordSkinPolicy(),
    this.minimum = Duration.zero,
    this.onLeave = RecordLeave.mayLeave,
    this.holdsStart = false,
    this.recordsOn = const {RecordKind.voice},
  }) : store = store ?? FakeRecordTakeStore(),
       sender = sender ?? FakeRecordSender();

  /// Where takes are kept.
  final RecordTakeStore store;

  /// Where takes go.
  final RecordSender sender;

  /// The host's rules.
  RecordRules rules;

  @override
  final RecordSkinPolicy skin;

  /// The shortest recording that is kept.
  final Duration minimum;

  /// What [leave] answers while there is something to lose. Takes are kept
  /// unless it is [RecordLeave.asksToDiscard].
  RecordLeave onLeave;

  /// Whether a start waits in starting for [open].
  bool holdsStart;

  /// The kinds whose finished take can be recorded on.
  final Set<RecordKind> recordsOn;

  /// The reason the next start or resume is refused with; used up by it.
  RecordRefusal? refuseNext;

  final ValueNotifier<RecordPhase> _phase = ValueNotifier(
    const RecordPhase.idle(),
  );
  final StreamController<RecordCue> _cues = StreamController.broadcast(
    sync: true,
  );
  bool _disposed = false;
  bool _locks = false;
  bool _raised = false;
  Completer<void>? _opening;
  // Bumped by whatever makes an answer still awaited worthless.
  int _turn = 0;
  int _files = 0;
  String _path = '';

  @override
  ValueListenable<RecordPhase> get phase => _phase;

  @override
  Stream<RecordCue> get cues => _cues.stream;

  void _go(RecordPhase phase, [RecordCue? cue]) {
    if (_disposed) return;
    _phase.value = phase;
    if (cue != null) _cues.add(cue);
  }

  void _idle(RecordKind kind, [RecordCue? cue]) {
    _turn++;
    _go(RecordPhase.idle(kind: kind), cue);
  }

  // ---- What a test does ----

  /// Lets a start held by [holdsStart] go on.
  void open() => _opening?.complete();

  /// Lets [time] pass in a recording, as loud as [level], 0 to 1.
  void record(Duration time, {double level = 0.5}) => _change((recording) {
    final peak = (level * RecordedTake.highestPeak).round();
    return recording.copyWith(
      elapsed: recording.elapsed + time,
      level: level,
      waveform: recording.kind == RecordKind.round
          ? null
          : [...recording.waveform, peak].take(RecordedTake.peaks).toList(),
    );
  });

  /// Gives a round recording its camera's picture, or a preview the recorded
  /// one.
  void show(RecordPicture picture) {
    if (_phase.value case final RecordPhase$Preview preview) {
      return _go(_with(preview, preview.take, picture: picture));
    }
    _change((recording) => recording.copyWith(picture: picture));
  }

  /// Ends a recording from outside, as a lost microphone does: into its
  /// preview.
  void interrupt() => stopToPreview();

  void _change(LiveRecording Function(LiveRecording recording) change) {
    switch (_phase.value) {
      case RecordPhase$RecordingHeld(:final recording):
        _go(RecordPhase.recordingHeld(change(recording)));
      case RecordPhase$RecordingLocked(:final recording):
        _go(RecordPhase.recordingLocked(change(recording)));
      case RecordPhase$Idle() ||
          RecordPhase$Starting() ||
          RecordPhase$Paused() ||
          RecordPhase$Preview() ||
          RecordPhase$Finishing() ||
          RecordPhase$Refused():
        break;
    }
  }

  // ---- Intents ----

  @override
  bool start(Object ownerKey, {bool raised = false}) {
    final before = _phase.value;
    if (_disposed || before is! RecordPhase$Idle) return false;
    _locks = false;
    _raised = raised;
    final turn = ++_turn;
    _go(RecordPhase.starting(ownerKey: ownerKey, kind: before.kind));
    unawaited(_open(turn, ownerKey, before.kind));
    return true;
  }

  Future<void> _open(int turn, Object ownerKey, RecordKind kind) async {
    final allowed = await rules.mayStart(ownerKey, kind);
    if (holdsStart) await (_opening = Completer<void>()).future;
    if (_disposed || turn != _turn) return;
    final reason = allowed ? refuseNext : const RecordRefusal.notAllowed();
    if (reason != null) {
      if (allowed) refuseNext = null;
      _go(
        RecordPhase.refused(ownerKey: ownerKey, kind: kind, reason: reason),
        RecordCue.refused,
      );
      return _idle(kind);
    }
    _path = '/recordings/${++_files}';
    final recording = LiveRecording(
      ownerKey: ownerKey,
      kind: kind,
      offersViewOnce: rules.offersViewOnce(ownerKey, kind),
    );
    _go(
      _locks
          ? RecordPhase.recordingLocked(recording)
          : RecordPhase.recordingHeld(recording),
      _raised ? RecordCue.raised : RecordCue.started,
    );
  }

  @override
  void lock() {
    switch (_phase.value) {
      case RecordPhase$Starting():
        _locks = true;
      case RecordPhase$RecordingHeld(:final recording):
        _go(RecordPhase.recordingLocked(recording), RecordCue.locked);
      case RecordPhase$Idle() ||
          RecordPhase$RecordingLocked() ||
          RecordPhase$Paused() ||
          RecordPhase$Preview() ||
          RecordPhase$Finishing() ||
          RecordPhase$Refused():
        break;
    }
  }

  @override
  void pause() {
    if (_phase.value
        case RecordPhase$RecordingHeld(:final recording) ||
            RecordPhase$RecordingLocked(:final recording)) {
      _go(RecordPhase.paused(recording.copyWith(level: 0)), RecordCue.paused);
    }
  }

  @override
  void resume() {
    final before = _phase.value;
    if (before case RecordPhase$Preview(canRecordOn: false)) return;
    if (before case RecordPhase$Paused() || RecordPhase$Preview()) {
      if (refuseNext case final reason?) {
        refuseNext = null;
        _go(
          RecordPhase.refused(
            ownerKey: before.ownerKey!,
            kind: before.kind,
            reason: reason,
          ),
          RecordCue.refused,
        );
        return _go(before);
      }
    }
    switch (before) {
      case RecordPhase$Paused(:final recording):
        _go(RecordPhase.recordingLocked(recording), RecordCue.resumed);
      case RecordPhase$Preview(
        :final ownerKey,
        :final take,
        :final offersViewOnce,
      ):
        final kept = _cut(take);
        _path = kept.path;
        _go(
          RecordPhase.recordingLocked(
            LiveRecording(
              ownerKey: ownerKey,
              kind: kept.kind,
              elapsed: kept.duration,
              waveform: kept.waveform,
              offersViewOnce: offersViewOnce,
              viewOnce: kept.viewOnce,
            ),
          ),
          RecordCue.resumed,
        );
      case RecordPhase$Idle() ||
          RecordPhase$Starting() ||
          RecordPhase$RecordingHeld() ||
          RecordPhase$RecordingLocked() ||
          RecordPhase$Finishing() ||
          RecordPhase$Refused():
        break;
    }
  }

  @override
  void stopToPreview() {
    if (_dropsStarting()) return;
    final recording = _recording;
    if (recording == null || _dropsShort(recording)) return;
    _go(_previewOf(recording), RecordCue.stopped);
  }

  @override
  void send() {
    if (_dropsStarting()) return;
    final before = _phase.value;
    final recording = _recording;
    final RecordPhase preview;
    if (recording != null) {
      preview = _previewOf(recording);
    } else if (before is RecordPhase$Preview) {
      preview = before;
    } else {
      return;
    }
    if (recording != null && _dropsShort(recording)) return;
    switch (rules.maySend(before.ownerKey!, before.kind)) {
      case RecordSendAnswer$No():
        return;
      case RecordSendAnswer$Send():
        unawaited(_finish(preview as RecordPhase$Preview));
      case RecordSendAnswer$Wait(:final decision):
        unawaited(_finish(preview as RecordPhase$Preview, decision));
    }
  }

  Future<void> _finish(
    RecordPhase$Preview preview, [
    Future<bool>? decision,
  ]) async {
    final RecordPhase$Preview(:ownerKey, :take) = preview;
    final turn = ++_turn;
    _go(RecordPhase.finishing(ownerKey: ownerKey, kind: take.kind));
    var sent = await (decision ?? Future.value(true));
    if (_disposed || turn != _turn) return;
    if (sent) sent = await sender.send(ownerKey, _cut(take));
    if (_disposed || turn != _turn) return;
    if (!sent) return _go(preview);
    unawaited(store.delete(ownerKey));
    _idle(take.kind, RecordCue.sent);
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
        unawaited(store.delete(before.ownerKey!));
        _idle(before.kind, RecordCue.cancelled);
      case RecordPhase$Preview():
        unawaited(store.delete(before.ownerKey));
        _idle(before.kind, RecordCue.previewDeleted);
    }
  }

  @override
  void switchKind(Object ownerKey, RecordKind kind) {
    final before = _phase.value;
    if (_disposed || before is! RecordPhase$Idle || before.kind == kind) return;
    unawaited(store.writeKind(ownerKey, kind));
    _idle(kind, RecordCue.kindSwitched);
  }

  @override
  void trim(RecordTrim? range) {
    if (_phase.value case final RecordPhase$Preview preview) {
      _go(_with(preview, preview.take.withTrim(range)));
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
        _go(_with(preview, preview.take.withViewOnce(viewOnce: viewOnce)));
      case RecordPhase():
        break;
    }
  }

  @override
  Future<void> restore(Object ownerKey) async {
    if (_disposed || _phase.value is! RecordPhase$Idle) return;
    final turn = ++_turn;
    final kind = await store.readKind(ownerKey);
    final take = await store.read(ownerKey);
    if (_disposed || turn != _turn) return;
    if (take == null) return _idle(kind ?? _phase.value.kind);
    _go(
      RecordPhase.preview(
        ownerKey: ownerKey,
        take: take,
        offersViewOnce: rules.offersViewOnce(ownerKey, take.kind),
        canRecordOn: recordsOn.contains(take.kind),
      ),
    );
  }

  @override
  RecordLeave leave(Object ownerKey, {bool mayAsk = true}) {
    final before = _phase.value;
    if (before.ownerKey != ownerKey) return RecordLeave.mayLeave;
    if (before is! RecordPhase$Starting &&
        before is! RecordPhase$Finishing &&
        onLeave != RecordLeave.mayLeave) {
      if (mayAsk) return onLeave;
      if (onLeave == RecordLeave.asksToDiscard) {
        cancel();
        return RecordLeave.mayLeave;
      }
    }
    final RecordedTake take;
    switch (before) {
      case RecordPhase$Idle() ||
          RecordPhase$Finishing() ||
          RecordPhase$Refused():
        return RecordLeave.mayLeave;
      case RecordPhase$Starting():
        cancel();
        return RecordLeave.mayLeave;
      case RecordPhase$RecordingHeld(:final recording) ||
          RecordPhase$RecordingLocked(:final recording) ||
          RecordPhase$Paused(:final recording):
        if (_dropsShort(recording)) return RecordLeave.mayLeave;
        take = _takeOf(recording);
      case RecordPhase$Preview():
        take = before.take;
    }
    unawaited(store.write(ownerKey, take));
    _idle(before.kind);
    return RecordLeave.mayLeave;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _turn++;
    await _cues.close();
  }

  // ---- Takes ----

  LiveRecording? get _recording => switch (_phase.value) {
    RecordPhase$RecordingHeld(:final recording) ||
    RecordPhase$RecordingLocked(:final recording) ||
    RecordPhase$Paused(:final recording) => recording,
    RecordPhase$Idle() ||
    RecordPhase$Starting() ||
    RecordPhase$Preview() ||
    RecordPhase$Finishing() ||
    RecordPhase$Refused() => null,
  };

  /// What ends while it starts was too short.
  bool _dropsStarting() {
    final before = _phase.value;
    if (before is! RecordPhase$Starting) return false;
    _idle(before.kind, RecordCue.tooShort);
    return true;
  }

  bool _dropsShort(LiveRecording recording) {
    if (recording.elapsed >= minimum) return false;
    unawaited(store.delete(recording.ownerKey));
    _idle(recording.kind, RecordCue.tooShort);
    return true;
  }

  RecordPhase$Preview _previewOf(LiveRecording recording) =>
      RecordPhase$Preview(
        ownerKey: recording.ownerKey,
        take: _takeOf(recording),
        offersViewOnce: recording.offersViewOnce,
        canRecordOn: recordsOn.contains(recording.kind),
      );

  RecordPhase _with(
    RecordPhase$Preview preview,
    RecordedTake take, {
    RecordPicture? picture,
  }) => RecordPhase.preview(
    ownerKey: preview.ownerKey,
    take: take,
    offersViewOnce: preview.offersViewOnce,
    canRecordOn: preview.canRecordOn,
    picture: picture ?? preview.picture,
  );

  RecordedTake _takeOf(LiveRecording recording) => RecordedTake(
    path: _path,
    kind: recording.kind,
    duration: recording.elapsed,
    waveform: recording.waveform,
    viewOnce: recording.viewOnce,
  );

  // The take as its own file: what the trim keeps, in a new one.
  RecordedTake _cut(RecordedTake take) {
    final RecordedTake(:trim, :duration, :waveform) = take;
    if (trim == null) return take;
    int peakAt(Duration time) => duration == Duration.zero
        ? 0
        : (waveform.length * time.inMicroseconds) ~/ duration.inMicroseconds;
    return RecordedTake(
      path: '${take.path}-cut',
      kind: take.kind,
      duration: trim.duration,
      waveform: waveform.sublist(
        peakAt(trim.start).clamp(0, waveform.length),
        peakAt(trim.end).clamp(0, waveform.length),
      ),
      viewOnce: take.viewOnce,
    );
  }
}
