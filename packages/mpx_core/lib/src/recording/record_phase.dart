import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/recording/record_camera.dart';
import 'package:mpx_core/src/recording/record_picture.dart';
import 'package:mpx_core/src/recording/record_playback.dart';
import 'package:mpx_core/src/recording/record_trim_rules.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';
import 'package:mpx_core/src/sound/sound_verdict.dart';
import 'package:mpx_core/src/speech/live_speech.dart';
import 'package:mpx_core/src/speech/speech_failure.dart';
import 'package:mpx_core/src/speech/spoken_text.dart';

/// Why a recording did not start, or could not go on.
@immutable
sealed class RecordRefusal {
  const RecordRefusal();

  /// The sound arbiter did not give the microphone.
  const factory RecordRefusal.sound(SoundRefusal reason) = RecordRefusal$Sound;

  /// The user or the system denies the microphone, or the camera for a round
  /// video.
  const factory RecordRefusal.permission() = RecordRefusal$Permission;

  /// The host's rules say no.
  const factory RecordRefusal.notAllowed() = RecordRefusal$NotAllowed;

  /// What was said could not be written down, in a dictation or in a text
  /// that was to be sent or kept.
  const factory RecordRefusal.speech(SpeechFailure reason) =
      RecordRefusal$Speech;

  /// The device, the recorder or the file failed.
  const factory RecordRefusal.failed() = RecordRefusal$Failed;
}

/// See [RecordRefusal.sound].
final class RecordRefusal$Sound extends RecordRefusal {
  /// Creates the refusal.
  const RecordRefusal$Sound(this.reason);

  /// The arbiter's reason.
  final SoundRefusal reason;

  @override
  bool operator ==(Object other) =>
      other is RecordRefusal$Sound && other.reason == reason;

  @override
  int get hashCode => Object.hash(RecordRefusal$Sound, reason);

  @override
  String toString() => 'RecordRefusal.sound(${reason.name})';
}

/// See [RecordRefusal.permission].
final class RecordRefusal$Permission extends RecordRefusal {
  /// Creates the refusal.
  const RecordRefusal$Permission();

  @override
  bool operator ==(Object other) => other is RecordRefusal$Permission;

  @override
  int get hashCode => (RecordRefusal$Permission).hashCode;

  @override
  String toString() => 'RecordRefusal.permission()';
}

/// See [RecordRefusal.notAllowed].
final class RecordRefusal$NotAllowed extends RecordRefusal {
  /// Creates the refusal.
  const RecordRefusal$NotAllowed();

  @override
  bool operator ==(Object other) => other is RecordRefusal$NotAllowed;

  @override
  int get hashCode => (RecordRefusal$NotAllowed).hashCode;

  @override
  String toString() => 'RecordRefusal.notAllowed()';
}

/// See [RecordRefusal.speech].
final class RecordRefusal$Speech extends RecordRefusal {
  /// Creates the refusal.
  const RecordRefusal$Speech(this.reason);

  /// The recogniser's reason.
  final SpeechFailure reason;

  @override
  bool operator ==(Object other) =>
      other is RecordRefusal$Speech && other.reason == reason;

  @override
  int get hashCode => Object.hash(RecordRefusal$Speech, reason);

  @override
  String toString() => 'RecordRefusal.speech($reason)';
}

/// See [RecordRefusal.failed].
final class RecordRefusal$Failed extends RecordRefusal {
  /// Creates the refusal.
  const RecordRefusal$Failed();

  @override
  bool operator ==(Object other) => other is RecordRefusal$Failed;

  @override
  int get hashCode => (RecordRefusal$Failed).hashCode;

  @override
  String toString() => 'RecordRefusal.failed()';
}

/// A recording under way, as a skin shows it.
@immutable
final class LiveRecording {
  /// Creates a recording.
  const LiveRecording({
    required this.ownerKey,
    required this.kind,
    this.elapsed = Duration.zero,
    this.level = 0,
    this.waveform = const [],
    this.offersViewOnce = false,
    this.viewOnce = false,
    this.picture,
    this.camera,
    this.speech,
  });

  /// Whose recording it is.
  final Object ownerKey;

  /// What it records.
  final RecordKind kind;

  /// How much is recorded; pauses do not count.
  final Duration elapsed;

  /// How loud it is now, 0 to 1.
  final double level;

  /// The loudness so far, as in [RecordedTake.waveform].
  final List<int> waveform;

  /// Whether the host lets this recording be opened only once.
  final bool offersViewOnce;

  /// Whether it will be opened only once.
  final bool viewOnce;

  /// The camera of a round video, once it gives frames.
  final RecordPicture? picture;

  /// What the camera of a round video can do and does; null for a voice.
  final RecordCamera? camera;

  /// What was said so far and what its recogniser does, from the lock on; null
  /// when it is not written down.
  final LiveSpeech? speech;

  /// The text of [speech].
  SpokenText? get transcript => speech?.text;

  /// A copy with the given values replaced.
  LiveRecording copyWith({
    Duration? elapsed,
    double? level,
    List<int>? waveform,
    bool? viewOnce,
    RecordPicture? picture,
    RecordCamera? camera,
    LiveSpeech? speech,
  }) => LiveRecording(
    ownerKey: ownerKey,
    kind: kind,
    elapsed: elapsed ?? this.elapsed,
    level: level ?? this.level,
    waveform: waveform ?? this.waveform,
    offersViewOnce: offersViewOnce,
    viewOnce: viewOnce ?? this.viewOnce,
    picture: picture ?? this.picture,
    camera: camera ?? this.camera,
    speech: speech ?? this.speech,
  );

  @override
  bool operator ==(Object other) =>
      other is LiveRecording &&
      other.ownerKey == ownerKey &&
      other.kind == kind &&
      other.elapsed == elapsed &&
      other.level == level &&
      listEquals(other.waveform, waveform) &&
      other.offersViewOnce == offersViewOnce &&
      other.viewOnce == viewOnce &&
      other.picture == picture &&
      other.camera == camera &&
      other.speech == speech;

  @override
  int get hashCode => Object.hash(
    ownerKey,
    kind,
    elapsed,
    level,
    Object.hashAll(waveform),
    offersViewOnce,
    viewOnce,
    picture,
    camera,
    speech,
  );

  @override
  String toString() =>
      'LiveRecording($ownerKey, ${kind.name}, $elapsed, level: $level, '
      'viewOnce: $viewOnce)';
}

/// A dictation under way, as a skin shows it.
@immutable
final class LiveDictation {
  /// Creates a dictation.
  const LiveDictation({
    required this.ownerKey,
    this.speech = const LiveSpeech(),
    this.elapsed = Duration.zero,
    this.level = 0,
  });

  /// Whose dictation it is.
  final Object ownerKey;

  /// What was said so far and what its recogniser does.
  final LiveSpeech speech;

  /// The text of [speech].
  SpokenText get text => speech.text;

  /// How long was listened; pauses do not count.
  final Duration elapsed;

  /// How loud it is now, 0 to 1.
  final double level;

  /// A copy with the given values replaced.
  LiveDictation copyWith({
    LiveSpeech? speech,
    Duration? elapsed,
    double? level,
  }) => LiveDictation(
    ownerKey: ownerKey,
    speech: speech ?? this.speech,
    elapsed: elapsed ?? this.elapsed,
    level: level ?? this.level,
  );

  @override
  bool operator ==(Object other) =>
      other is LiveDictation &&
      other.ownerKey == ownerKey &&
      other.speech == speech &&
      other.elapsed == elapsed &&
      other.level == level;

  @override
  int get hashCode => Object.hash(ownerKey, speech, elapsed, level);

  @override
  String toString() =>
      'LiveDictation($ownerKey, $speech, $elapsed, level: $level)';
}

/// How far a recording that starts has come. A start goes through them in this
/// order and may skip one.
enum RecordStartStep {
  /// The host's rules and the access are looked at. Where a platform does not
  /// say whether it asks the person, its question may be up here too.
  checking,

  /// The system asks the person for the microphone or the camera and waits for
  /// the answer. A skin draws nothing under the question.
  asking,

  /// Access is there; the sound and the device are opened.
  opening,
}

/// Where the one record session of an app is.
@immutable
sealed class RecordPhase {
  const RecordPhase();

  /// Nothing is recorded; the next recording is of [kind].
  const factory RecordPhase.idle({RecordKind kind}) = RecordPhase$Idle;

  /// Asked to record, and not recording yet.
  const factory RecordPhase.starting({
    required Object ownerKey,
    required RecordKind kind,
    RecordStartStep step,
    RecordCamera? camera,
    bool isLocked,
  }) = RecordPhase$Starting;

  /// Recording for as long as it is held.
  const factory RecordPhase.recordingHeld(LiveRecording recording) =
      RecordPhase$RecordingHeld;

  /// Recording by itself.
  const factory RecordPhase.recordingLocked(LiveRecording recording) =
      RecordPhase$RecordingLocked;

  /// The recording stands still and may go on.
  const factory RecordPhase.paused(LiveRecording recording) =
      RecordPhase$Paused;

  /// The recording is a take that can be heard, trimmed, sent, or recorded
  /// on.
  const factory RecordPhase.preview({
    required Object ownerKey,
    required RecordedTake take,
    bool offersViewOnce,
    bool canRecordOn,
    RecordTrimRules? trimRules,
    RecordPlayback? playback,
    RecordPicture? picture,
    LiveSpeech? speech,
  }) = RecordPhase$Preview;

  /// Writing down what is said for as long as it is held. No voice is
  /// recorded.
  const factory RecordPhase.dictatingHeld(LiveDictation dictation) =
      RecordPhase$DictatingHeld;

  /// Writing down what is said by itself.
  const factory RecordPhase.dictatingLocked(LiveDictation dictation) =
      RecordPhase$DictatingLocked;

  /// The dictation stands still and may go on.
  const factory RecordPhase.dictationPaused(LiveDictation dictation) =
      RecordPhase$DictationPaused;

  /// The recording or the dictation ends and is handed over.
  const factory RecordPhase.finishing({
    required Object ownerKey,
    required RecordKind kind,
    LiveSpeech? speech,
  }) = RecordPhase$Finishing;

  /// The recording was refused. The session goes to idle right after, in the
  /// same turn: a listener hears of it, a build never has to draw it.
  const factory RecordPhase.refused({
    required Object ownerKey,
    required RecordKind kind,
    required RecordRefusal reason,
  }) = RecordPhase$Refused;

  /// Whose recording it is; null in idle.
  Object? get ownerKey;

  /// What is recorded, or would be next.
  RecordKind get kind;
}

/// See [RecordPhase.idle].
final class RecordPhase$Idle extends RecordPhase {
  /// Creates the phase.
  const RecordPhase$Idle({this.kind = RecordKind.voice});

  @override
  final RecordKind kind;

  @override
  Object? get ownerKey => null;

  @override
  bool operator ==(Object other) =>
      other is RecordPhase$Idle && other.kind == kind;

  @override
  int get hashCode => Object.hash(RecordPhase$Idle, kind);

  @override
  String toString() => 'RecordPhase.idle(${kind.name})';
}

/// See [RecordPhase.starting].
final class RecordPhase$Starting extends RecordPhase {
  /// Creates the phase.
  const RecordPhase$Starting({
    required this.ownerKey,
    required this.kind,
    this.step = RecordStartStep.checking,
    this.camera,
    this.isLocked = false,
  });

  @override
  final Object ownerKey;

  @override
  final RecordKind kind;

  /// How far it has come.
  final RecordStartStep step;

  /// What the camera of a round video will be able to do, for a skin that
  /// shows its buttons already; they do nothing before it records. Null for a
  /// voice, and until it is known: a platform that cannot tell before the
  /// camera is open says it with the recording.
  final RecordCamera? camera;

  /// Whether it stands by itself already, so that letting the button go does
  /// not end it: a dictation of a platform that locks one from its start.
  final bool isLocked;

  /// A copy with the given values replaced.
  RecordPhase$Starting copyWith({
    RecordStartStep? step,
    RecordCamera? camera,
  }) => RecordPhase$Starting(
    ownerKey: ownerKey,
    kind: kind,
    step: step ?? this.step,
    camera: camera ?? this.camera,
    isLocked: isLocked,
  );

  @override
  bool operator ==(Object other) =>
      other is RecordPhase$Starting &&
      other.ownerKey == ownerKey &&
      other.kind == kind &&
      other.step == step &&
      other.camera == camera &&
      other.isLocked == isLocked;

  @override
  int get hashCode =>
      Object.hash(RecordPhase$Starting, ownerKey, kind, step, camera, isLocked);

  @override
  String toString() =>
      'RecordPhase.starting($ownerKey, ${kind.name}, ${step.name})';
}

/// See [RecordPhase.recordingHeld].
final class RecordPhase$RecordingHeld extends RecordPhase {
  /// Creates the phase.
  const RecordPhase$RecordingHeld(this.recording);

  /// The recording.
  final LiveRecording recording;

  @override
  Object get ownerKey => recording.ownerKey;

  @override
  RecordKind get kind => recording.kind;

  @override
  bool operator ==(Object other) =>
      other is RecordPhase$RecordingHeld && other.recording == recording;

  @override
  int get hashCode => Object.hash(RecordPhase$RecordingHeld, recording);

  @override
  String toString() => 'RecordPhase.recordingHeld($recording)';
}

/// See [RecordPhase.recordingLocked].
final class RecordPhase$RecordingLocked extends RecordPhase {
  /// Creates the phase.
  const RecordPhase$RecordingLocked(this.recording);

  /// The recording.
  final LiveRecording recording;

  @override
  Object get ownerKey => recording.ownerKey;

  @override
  RecordKind get kind => recording.kind;

  @override
  bool operator ==(Object other) =>
      other is RecordPhase$RecordingLocked && other.recording == recording;

  @override
  int get hashCode => Object.hash(RecordPhase$RecordingLocked, recording);

  @override
  String toString() => 'RecordPhase.recordingLocked($recording)';
}

/// See [RecordPhase.paused].
final class RecordPhase$Paused extends RecordPhase {
  /// Creates the phase.
  const RecordPhase$Paused(this.recording);

  /// The recording.
  final LiveRecording recording;

  @override
  Object get ownerKey => recording.ownerKey;

  @override
  RecordKind get kind => recording.kind;

  @override
  bool operator ==(Object other) =>
      other is RecordPhase$Paused && other.recording == recording;

  @override
  int get hashCode => Object.hash(RecordPhase$Paused, recording);

  @override
  String toString() => 'RecordPhase.paused($recording)';
}

/// See [RecordPhase.preview].
final class RecordPhase$Preview extends RecordPhase {
  /// Creates the phase.
  const RecordPhase$Preview({
    required this.ownerKey,
    required this.take,
    this.offersViewOnce = false,
    this.canRecordOn = true,
    this.trimRules,
    this.playback,
    this.picture,
    this.speech,
  });

  @override
  final Object ownerKey;

  /// The take, with its trim.
  final RecordedTake take;

  /// Whether the host lets this take be opened only once.
  final bool offersViewOnce;

  /// Whether the recorder can go on after this take. Without it a resume is
  /// ignored, and a skin offers none.
  final bool canRecordOn;

  /// How this take may be cut; null when it may not. Without it a trim is
  /// ignored, and a skin draws no handles.
  final RecordTrimRules? trimRules;

  /// Whether it is being heard, and where; null when nothing can play it. It
  /// changes many times a second while it plays.
  final RecordPlayback? playback;

  /// The recorded picture of a round video, once it gives frames.
  final RecordPicture? picture;

  /// What the recogniser does for this take, or did at last: more words may
  /// come into its transcript until the stage is over. Its text is that of the
  /// whole take, as [RecordedTake.transcript] is. Null where none was asked, and
  /// for a take that was kept.
  final LiveSpeech? speech;

  /// Whether words may still come into the take's transcript.
  bool get awaitsWords => !(speech?.stage.isOver ?? true);

  @override
  RecordKind get kind => take.kind;

  @override
  bool operator ==(Object other) =>
      other is RecordPhase$Preview &&
      other.ownerKey == ownerKey &&
      other.take == take &&
      other.offersViewOnce == offersViewOnce &&
      other.canRecordOn == canRecordOn &&
      other.trimRules == trimRules &&
      other.playback == playback &&
      other.picture == picture &&
      other.speech == speech;

  @override
  int get hashCode => Object.hash(
    RecordPhase$Preview,
    ownerKey,
    take,
    offersViewOnce,
    canRecordOn,
    trimRules,
    playback,
    picture,
    speech,
  );

  @override
  String toString() => 'RecordPhase.preview($ownerKey, $take, $playback)';
}

/// See [RecordPhase.dictatingHeld].
final class RecordPhase$DictatingHeld extends RecordPhase {
  /// Creates the phase.
  const RecordPhase$DictatingHeld(this.dictation);

  /// The dictation.
  final LiveDictation dictation;

  @override
  Object get ownerKey => dictation.ownerKey;

  /// A dictation stands in a voice's place.
  @override
  RecordKind get kind => RecordKind.voice;

  @override
  bool operator ==(Object other) =>
      other is RecordPhase$DictatingHeld && other.dictation == dictation;

  @override
  int get hashCode => Object.hash(RecordPhase$DictatingHeld, dictation);

  @override
  String toString() => 'RecordPhase.dictatingHeld($dictation)';
}

/// See [RecordPhase.dictatingLocked].
final class RecordPhase$DictatingLocked extends RecordPhase {
  /// Creates the phase.
  const RecordPhase$DictatingLocked(this.dictation);

  /// The dictation.
  final LiveDictation dictation;

  @override
  Object get ownerKey => dictation.ownerKey;

  /// A dictation stands in a voice's place.
  @override
  RecordKind get kind => RecordKind.voice;

  @override
  bool operator ==(Object other) =>
      other is RecordPhase$DictatingLocked && other.dictation == dictation;

  @override
  int get hashCode => Object.hash(RecordPhase$DictatingLocked, dictation);

  @override
  String toString() => 'RecordPhase.dictatingLocked($dictation)';
}

/// See [RecordPhase.dictationPaused].
final class RecordPhase$DictationPaused extends RecordPhase {
  /// Creates the phase.
  const RecordPhase$DictationPaused(this.dictation);

  /// The dictation.
  final LiveDictation dictation;

  @override
  Object get ownerKey => dictation.ownerKey;

  /// A dictation stands in a voice's place.
  @override
  RecordKind get kind => RecordKind.voice;

  @override
  bool operator ==(Object other) =>
      other is RecordPhase$DictationPaused && other.dictation == dictation;

  @override
  int get hashCode => Object.hash(RecordPhase$DictationPaused, dictation);

  @override
  String toString() => 'RecordPhase.dictationPaused($dictation)';
}

/// See [RecordPhase.finishing].
final class RecordPhase$Finishing extends RecordPhase {
  /// Creates the phase.
  const RecordPhase$Finishing({
    required this.ownerKey,
    required this.kind,
    this.speech,
  });

  @override
  final Object ownerKey;

  @override
  final RecordKind kind;

  /// The text whose last words are waited for, with what its recogniser does:
  /// a model may still be on its way. The wait has no end of its own; the
  /// person ends it with `skipLastWords` or `cancel`. Null while nothing is
  /// waited for but the hand-over itself.
  final LiveSpeech? speech;

  @override
  bool operator ==(Object other) =>
      other is RecordPhase$Finishing &&
      other.ownerKey == ownerKey &&
      other.kind == kind &&
      other.speech == speech;

  @override
  int get hashCode =>
      Object.hash(RecordPhase$Finishing, ownerKey, kind, speech);

  @override
  String toString() => 'RecordPhase.finishing($ownerKey, ${kind.name})';
}

/// See [RecordPhase.refused].
final class RecordPhase$Refused extends RecordPhase {
  /// Creates the phase.
  const RecordPhase$Refused({
    required this.ownerKey,
    required this.kind,
    required this.reason,
  });

  @override
  final Object ownerKey;

  @override
  final RecordKind kind;

  /// Why.
  final RecordRefusal reason;

  @override
  bool operator ==(Object other) =>
      other is RecordPhase$Refused &&
      other.ownerKey == ownerKey &&
      other.kind == kind &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(RecordPhase$Refused, ownerKey, kind, reason);

  @override
  String toString() => 'RecordPhase.refused($ownerKey, $reason)';
}
