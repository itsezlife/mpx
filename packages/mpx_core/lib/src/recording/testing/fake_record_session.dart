import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/recording/record_camera.dart';
import 'package:mpx_core/src/recording/record_phase.dart';
import 'package:mpx_core/src/recording/record_picture.dart';
import 'package:mpx_core/src/recording/record_playback.dart';
import 'package:mpx_core/src/recording/record_seams.dart';
import 'package:mpx_core/src/recording/record_session.dart';
import 'package:mpx_core/src/recording/record_skin_policy.dart';
import 'package:mpx_core/src/recording/record_speech.dart';
import 'package:mpx_core/src/recording/record_speech_policy.dart';
import 'package:mpx_core/src/recording/record_trim_rules.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';
import 'package:mpx_core/src/recording/spoken_text.dart';
import 'package:mpx_core/src/recording/testing/fake_record_sender.dart';
import 'package:mpx_core/src/recording/testing/fake_record_take_store.dart';

/// A [RecordSession] without a recorder: no microphone, no file, no clock.
///
/// It moves through the phases as the contract says. A test lets time pass
/// with [record] and, in a preview that plays, with [listen], says what was
/// spoken with [hear] and what goes wrong with [refuseNext] and
/// [refuseNextPlay].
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
    this.trimRules = RecordTrimRules.android,
    this.plays = true,
    this.camera = const RecordCamera(
      canSwitch: true,
      hasFlash: true,
      lightsScreen: true,
      canZoom: true,
    ),
    this.knowsCamera = true,
    this.holdsSwitch = false,
    this.longest = const {},
    this.speech,
    this.speechPolicy = RecordSpeechPolicy.android,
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

  /// How a take may be cut; null for a session that cuts none.
  final RecordTrimRules? trimRules;

  /// The camera a round starts with. Changed, it lights the screen if it did
  /// not, and the other way round.
  final RecordCamera camera;

  /// Whether [camera] is described while a round starts.
  final bool knowsCamera;

  /// Whether a change of the camera waits for [endSwitch].
  bool holdsSwitch;

  /// How long each kind may be, told by [longestOf]. Nothing ends by itself.
  final Map<RecordKind, Duration> longest;

  /// Whether a preview can be heard.
  final bool plays;

  /// The host's part in dictation. Its recogniser is not asked: a test says
  /// what it heard with [hear].
  final RecordSpeech? speech;

  /// Which uses of [speech] there are.
  final RecordSpeechPolicy speechPolicy;

  /// Whether the next start asks the person and waits for [answer]; used up by
  /// it.
  bool asksNext = false;

  /// The reason the next start or resume is refused with; used up by it.
  RecordRefusal? refuseNext;

  /// The reason the next play of a preview is refused with; used up by it.
  RecordRefusal? refuseNextPlay;

  /// The first picture of every round video it records; null for none.
  Uint8List? cover;

  /// Whether the preview played when a finger took hold of it; null while none
  /// does.
  bool? _playedBefore;

  final ValueNotifier<RecordPhase> _phase = ValueNotifier(
    const RecordPhase.idle(),
  );
  final StreamController<RecordCue> _cues = StreamController.broadcast(
    sync: true,
  );
  bool _disposed = false;
  bool _locks = false;
  bool _raised = false;

  /// Whether what starts is a dictation.
  bool _dictates = false;
  Completer<void>? _opening;
  Completer<bool>? _asking;
  // Bumped by whatever makes an answer still awaited worthless.
  int _turn = 0;
  int _files = 0;
  String _path = '';

  /// What was said in the recording under way; null when it is not written
  /// down.
  SpokenText? _said;

  /// What was said in the take it goes on from, and how long that is.
  SpokenText _saidBefore = const SpokenText();
  Duration _before = Duration.zero;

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

  /// Answers the question of [asksNext].
  void answer({required bool allowed}) => _asking?.complete(allowed);

  /// Lets [time] pass in a recording or a dictation, as loud as [level], 0 to
  /// 1.
  void record(Duration time, {double level = 0.5}) {
    _changeDictation(
      (dictation) =>
          dictation.copyWith(elapsed: dictation.elapsed + time, level: level),
    );
    _change((recording) {
      final peak = (level * RecordedTake.highestPeak).round();
      return recording.copyWith(
        elapsed: recording.elapsed + time,
        level: level,
        waveform: recording.kind == RecordKind.round
            ? null
            : [...recording.waveform, peak].take(RecordedTake.peaks).toList(),
      );
    });
  }

  /// Hears [text], the whole of it since the dictation or the recording began
  /// or went on from a take.
  void hear(SpokenText text) {
    _changeDictation((dictation) => dictation.copyWith(text: text));
    if (_said == null) return;
    _said = _saidBefore.followedBy(text, at: _before);
    _change((recording) => recording);
  }

  /// Lets [time] pass in a preview, which is heard if it plays.
  void listen(Duration time) {
    final preview = _phase.value;
    if (preview is! RecordPhase$Preview) return;
    final playback = preview.playback;
    if (playback == null || !playback.isPlaying) return;
    final (_, end) = _keptOf(preview.take);
    final position = playback.position + time;
    _go(
      _with(
        preview,
        preview.take,
        playback: position < end
            ? RecordPlayback(isPlaying: true, position: position)
            : RecordPlayback(position: end),
      ),
    );
  }

  static (Duration, Duration) _keptOf(RecordedTake take) =>
      (take.trim?.start ?? Duration.zero, take.trim?.end ?? take.duration);

  /// Gives a round recording its camera's picture, or a preview the recorded
  /// one.
  void show(RecordPicture picture) {
    if (_phase.value case final RecordPhase$Preview preview) {
      return _go(_with(preview, preview.take, picture: picture));
    }
    _change((recording) => recording.copyWith(picture: picture));
  }

  /// Ends a change of the camera held by [holdsSwitch], with [camera] now.
  void endSwitch(RecordCamera camera) {
    if (_phase.value case RecordPhase$Paused(:final recording)) {
      return _go(RecordPhase.paused(recording.copyWith(camera: camera)));
    }
    _change((recording) => recording.copyWith(camera: camera));
  }

  /// Ends a recording from outside, as a lost microphone does: into its
  /// preview. A dictation is paused.
  void interrupt() => _dictation == null ? stopToPreview() : pause();

  void _changeDictation(LiveDictation Function(LiveDictation) change) {
    switch (_phase.value) {
      case RecordPhase$DictatingHeld(:final dictation):
        _go(RecordPhase.dictatingHeld(change(dictation)));
      case RecordPhase$DictatingLocked(:final dictation):
        _go(RecordPhase.dictatingLocked(change(dictation)));
      case RecordPhase():
        break;
    }
  }

  void _change(LiveRecording Function(LiveRecording recording) change) {
    switch (_phase.value) {
      case RecordPhase$RecordingHeld(:final recording):
        _go(RecordPhase.recordingHeld(change(recording)));
      case RecordPhase$RecordingLocked(:final recording):
        _go(
          RecordPhase.recordingLocked(
            change(recording).copyWith(transcript: _said),
          ),
        );
      case RecordPhase():
        break;
    }
  }

  // ---- Intents ----

  @override
  Duration? longestOf(RecordKind kind) => longest[kind];

  @override
  void switchCamera() {
    final camera = _camera;
    if (camera == null || !camera.canSwitch) return;
    _change(
      (recording) => recording.copyWith(
        camera: camera.copyWith(isSwitching: true, isFlashOn: false),
      ),
    );
    if (holdsSwitch) return;
    final turn = _turn;
    scheduleMicrotask(() {
      if (_disposed || turn != _turn) return;
      endSwitch(
        camera.copyWith(isFlashOn: false, lightsScreen: !camera.lightsScreen),
      );
    });
  }

  @override
  void setFlash({required bool on}) {
    final camera = _camera;
    if (camera == null || !camera.hasFlash) return;
    _change(
      (recording) => recording.copyWith(camera: camera.copyWith(isFlashOn: on)),
    );
  }

  /// The scales [zoom] was told while it could, and null for every end.
  final List<double?> zooms = [];

  @override
  void zoom(double scale) {
    if (_camera?.canZoom ?? false) zooms.add(scale);
  }

  @override
  void endZoom() {
    if (zooms.lastOrNull != null) zooms.add(null);
  }

  /// The camera while a round records and it does not change.
  RecordCamera? get _camera => switch (_phase.value) {
    RecordPhase$RecordingHeld(:final recording) ||
    RecordPhase$RecordingLocked(
      :final recording,
    ) when !(recording.camera?.isSwitching ?? true) => recording.camera,
    RecordPhase() => null,
  };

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

  Future<void> _open(
    int turn,
    Object ownerKey,
    RecordKind kind, {
    bool dictates = false,
  }) async {
    _dictates = dictates;
    final allowed = await (dictates
        ? Future.value(true)
        : rules.mayStart(ownerKey, kind));
    if (_disposed || turn != _turn) return;
    var hasAccess = true;
    if (allowed && asksNext) {
      asksNext = false;
      _step(RecordStartStep.asking);
      hasAccess = await (_asking = Completer<bool>()).future;
      if (_disposed || turn != _turn) return;
    }
    final opens = allowed && hasAccess;
    if (opens) _step(RecordStartStep.opening);
    if (holdsStart) await (_opening = Completer<void>()).future;
    if (_disposed || turn != _turn) return;
    final reason = switch ((allowed, hasAccess)) {
      (false, _) => const RecordRefusal.notAllowed(),
      (_, false) => const RecordRefusal.permission(),
      _ => refuseNext,
    };
    if (reason != null) {
      if (opens) refuseNext = null;
      _go(
        RecordPhase.refused(ownerKey: ownerKey, kind: kind, reason: reason),
        RecordCue.refused,
      );
      return _idle(kind);
    }
    if (dictates) {
      final dictation = LiveDictation(ownerKey: ownerKey);
      return _go(
        _locks
            ? RecordPhase.dictatingLocked(dictation)
            : RecordPhase.dictatingHeld(dictation),
        RecordCue.started,
      );
    }
    _said =
        kind == RecordKind.voice &&
            (speech?.transcribesFor(ownerKey, speechPolicy) ?? false)
        ? const SpokenText()
        : null;
    _saidBefore = const SpokenText();
    _before = Duration.zero;
    _path = '/recordings/${++_files}';
    final recording = LiveRecording(
      ownerKey: ownerKey,
      kind: kind,
      offersViewOnce: rules.offersViewOnce(ownerKey, kind),
      camera: kind == RecordKind.round ? camera : null,
    );
    _go(
      _locks
          ? RecordPhase.recordingLocked(recording.copyWith(transcript: _said))
          : RecordPhase.recordingHeld(recording),
      _raised ? RecordCue.raised : RecordCue.started,
    );
  }

  void _step(RecordStartStep step) {
    if (_phase.value case final RecordPhase$Starting starting) {
      final describes = knowsCamera && starting.kind == RecordKind.round;
      _go(starting.copyWith(step: step, camera: describes ? camera : null));
    }
  }

  @override
  void lock() {
    switch (_phase.value) {
      case RecordPhase$Starting():
        _locks = true;
      case RecordPhase$RecordingHeld(:final recording):
        _go(
          RecordPhase.recordingLocked(recording.copyWith(transcript: _said)),
          RecordCue.locked,
        );
      case RecordPhase$DictatingHeld(:final dictation):
        _go(RecordPhase.dictatingLocked(dictation), RecordCue.locked);
      case RecordPhase():
        break;
    }
  }

  // ---- Dictation ----

  @override
  RecordDictationOffer dictationFor(Object ownerKey) =>
      speech?.offerFor(ownerKey, speechPolicy) ?? RecordDictationOffer.none;

  @override
  bool dictate(Object ownerKey) {
    final before = _phase.value;
    if (_disposed ||
        before.kind != RecordKind.voice ||
        dictationFor(ownerKey) == RecordDictationOffer.none) {
      return false;
    }
    switch (before) {
      case RecordPhase$Idle():
        _locks = false;
        final turn = ++_turn;
        _go(RecordPhase.starting(ownerKey: ownerKey, kind: before.kind));
        unawaited(_open(turn, ownerKey, before.kind, dictates: true));
        return true;
      case RecordPhase$Starting() || RecordPhase$RecordingHeld()
          when before.ownerKey == ownerKey:
        _turn++;
        _go(
          RecordPhase.dictatingLocked(LiveDictation(ownerKey: ownerKey)),
          RecordCue.started,
        );
        return true;
      case RecordPhase():
        return false;
    }
  }

  @override
  void keepText() {
    if (_dictates && _dropsStarting()) return;
    final dictation = _dictation;
    if (dictation == null) return;
    unawaited(_endDictation(dictation, sends: false));
  }

  @override
  void sendText() {
    if (_dictates && _dropsStarting()) return;
    if (_dictation case final dictation?) {
      unawaited(_endDictation(dictation, sends: true));
    } else if (_phase.value case final RecordPhase$Preview preview) {
      unawaited(_sendTextOf(preview));
    }
  }

  Future<void> _endDictation(
    LiveDictation dictation, {
    required bool sends,
  }) async {
    final LiveDictation(:ownerKey, :text) = dictation;
    final turn = ++_turn;
    _go(RecordPhase.finishing(ownerKey: ownerKey, kind: RecordKind.voice));
    await null;
    if (_disposed || turn != _turn) return;
    if (text.isEmpty) return _idle(RecordKind.voice, RecordCue.tooShort);
    if (!sends) {
      speech!.sink.keep(ownerKey, text.text);
      return _idle(RecordKind.voice, RecordCue.stopped);
    }
    final sent = await speech!.sink.send(ownerKey, text.text);
    if (_disposed || turn != _turn) return;
    if (sent) return _idle(RecordKind.voice, RecordCue.sent);
    _go(RecordPhase.dictationPaused(dictation.copyWith(level: 0)));
  }

  Future<void> _sendTextOf(RecordPhase$Preview preview) async {
    final RecordPhase$Preview(:ownerKey, :take) = preview;
    final text = take.keptTranscript?.text ?? '';
    final speech = this.speech;
    if (text.isEmpty || speech == null) return;
    final turn = ++_turn;
    _go(RecordPhase.finishing(ownerKey: ownerKey, kind: take.kind));
    final sent = await speech.sink.send(ownerKey, text);
    if (_disposed || turn != _turn) return;
    if (!sent) return _go(_paused(preview));
    unawaited(store.delete(ownerKey));
    _idle(take.kind, RecordCue.sent);
  }

  LiveDictation? get _dictation => switch (_phase.value) {
    RecordPhase$DictatingHeld(:final dictation) ||
    RecordPhase$DictatingLocked(:final dictation) ||
    RecordPhase$DictationPaused(:final dictation) => dictation,
    RecordPhase() => null,
  };

  @override
  void pause() {
    if (_phase.value
        case RecordPhase$DictatingHeld(:final dictation) ||
            RecordPhase$DictatingLocked(:final dictation)) {
      return _go(
        RecordPhase.dictationPaused(dictation.copyWith(level: 0)),
        RecordCue.paused,
      );
    }
    if (_phase.value
        case RecordPhase$RecordingHeld(:final recording) ||
            RecordPhase$RecordingLocked(:final recording)) {
      final still = recording.copyWith(
        level: 0,
        camera: recording.camera?.copyWith(isFlashOn: false),
      );
      _go(RecordPhase.paused(still), RecordCue.paused);
    }
  }

  @override
  void resume() {
    final before = _phase.value;
    if (before case RecordPhase$Preview(canRecordOn: false)) return;
    if (before
        case RecordPhase$Paused() ||
            RecordPhase$Preview() ||
            RecordPhase$DictationPaused()) {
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
        return _go(before is RecordPhase$Preview ? _paused(before) : before);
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
        // Without what was said before, the text would lack its beginning.
        _said = speech?.transcribesFor(ownerKey, speechPolicy) ?? false
            ? take.keptTranscript
            : null;
        _saidBefore = _said ?? const SpokenText();
        _before = kept.duration;
        _go(
          RecordPhase.recordingLocked(
            LiveRecording(
              ownerKey: ownerKey,
              kind: kept.kind,
              elapsed: kept.duration,
              waveform: kept.waveform,
              offersViewOnce: offersViewOnce,
              viewOnce: kept.viewOnce,
              camera: kept.kind == RecordKind.round ? camera : null,
              transcript: _said,
            ),
          ),
          RecordCue.resumed,
        );
      case RecordPhase$DictationPaused(:final dictation):
        _go(RecordPhase.dictatingLocked(dictation), RecordCue.resumed);
      case RecordPhase():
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
    if (sent) {
      sent = await sender.send(ownerKey, _cut(take).withTranscript(null));
    }
    if (_disposed || turn != _turn) return;
    if (!sent) return _go(_paused(preview));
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
          RecordPhase$Paused() ||
          RecordPhase$DictatingHeld() ||
          RecordPhase$DictatingLocked() ||
          RecordPhase$DictationPaused():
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
  void trim(RecordTrim? range, {bool settled = true}) {
    final preview = _phase.value;
    if (preview is! RecordPhase$Preview) return;
    final RecordPhase$Preview(:take, :trimRules, :playback) = preview;
    if (trimRules == null) return;
    final cut = take.withTrim(
      range == null
          ? null
          : trimRules.fit(
              range,
              take.duration,
              keepsEnd: range.end == _keptOf(take).$2,
            ),
    );
    final played = _playedBefore ?? playback?.isPlaying ?? false;
    _playedBefore = settled ? null : played;
    _go(
      _with(
        preview,
        cut,
        playback: playback == null
            ? null
            : RecordPlayback(
                isPlaying: settled && played,
                refusal: playback.refusal,
                position: _keptOf(cut).$1,
              ),
      ),
    );
  }

  @override
  void playPreview() {
    final preview = _phase.value;
    if (preview is! RecordPhase$Preview) return;
    final playback = preview.playback;
    if (playback == null || playback.isPlaying) return;
    _playedBefore = null;
    final (start, end) = _keptOf(preview.take);
    final reason = refuseNextPlay;
    refuseNextPlay = null;
    _go(
      _with(
        preview,
        preview.take,
        playback: RecordPlayback(
          isPlaying: reason == null,
          position: playback.position < end ? playback.position : start,
          refusal: reason,
        ),
      ),
    );
  }

  @override
  void pausePreview() {
    if (_phase.value
        case final RecordPhase$Preview preview &&
            RecordPhase$Preview(:final playback?)) {
      _playedBefore = null;
      _go(
        _with(
          preview,
          preview.take,
          playback: RecordPlayback(
            position: playback.position,
            refusal: playback.refusal,
          ),
        ),
      );
    }
  }

  @override
  void seekPreview(Duration position, {bool settled = true}) {
    if (_phase.value
        case final RecordPhase$Preview preview &&
            RecordPhase$Preview(:final playback?)) {
      final (start, end) = _keptOf(preview.take);
      final played = _playedBefore ?? playback.isPlaying;
      _playedBefore = settled ? null : played;
      _go(
        _with(
          preview,
          preview.take,
          playback: RecordPlayback(
            isPlaying: settled && played,
            refusal: playback.refusal,
            position: position < start
                ? start
                : position > end
                ? end
                : position,
          ),
        ),
      );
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
      _previewWith(
        ownerKey,
        take,
        offersViewOnce: rules.offersViewOnce(ownerKey, take.kind),
      ),
    );
  }

  @override
  RecordLeave leave(Object ownerKey, {bool mayAsk = true}) {
    final before = _phase.value;
    if (before.ownerKey != ownerKey) return RecordLeave.mayLeave;
    if (_dictation case LiveDictation(:final text)) {
      if (!text.isEmpty) speech!.sink.keep(ownerKey, text.text);
      _idle(before.kind);
      return RecordLeave.mayLeave;
    }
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
      case RecordPhase$DictatingHeld() ||
          RecordPhase$DictatingLocked() ||
          RecordPhase$DictationPaused():
        return RecordLeave.mayLeave;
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
    RecordPhase() => null,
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

  RecordPhase$Preview _previewOf(LiveRecording recording) => _previewWith(
    recording.ownerKey,
    _takeOf(recording),
    offersViewOnce: recording.offersViewOnce,
  );

  /// The preview of [take], standing at its start.
  RecordPhase$Preview _previewWith(
    Object ownerKey,
    RecordedTake take, {
    required bool offersViewOnce,
  }) => RecordPhase$Preview(
    ownerKey: ownerKey,
    take: take,
    offersViewOnce: offersViewOnce,
    canRecordOn: recordsOn.contains(take.kind),
    trimRules: (trimRules?.offersFor(take.duration) ?? false)
        ? trimRules
        : null,
    playback: plays ? RecordPlayback(position: _keptOf(take).$1) : null,
  );

  /// [preview] again, after it was gone.
  RecordPhase _paused(RecordPhase$Preview preview) {
    _playedBefore = null;
    return _with(
      preview,
      preview.take,
      playback: switch (preview.playback) {
        RecordPlayback(:final position) => RecordPlayback(position: position),
        null => null,
      },
    );
  }

  RecordPhase _with(
    RecordPhase$Preview preview,
    RecordedTake take, {
    RecordPlayback? playback,
    RecordPicture? picture,
  }) => RecordPhase.preview(
    ownerKey: preview.ownerKey,
    take: take,
    offersViewOnce: preview.offersViewOnce,
    canRecordOn: preview.canRecordOn,
    trimRules: preview.trimRules,
    playback: playback ?? preview.playback,
    picture: picture ?? preview.picture,
  );

  RecordedTake _takeOf(LiveRecording recording) => RecordedTake(
    path: _path,
    kind: recording.kind,
    duration: recording.elapsed,
    waveform: recording.waveform,
    viewOnce: recording.viewOnce,
    transcript: recording.transcript,
    cover: recording.kind == RecordKind.round ? cover : null,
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
