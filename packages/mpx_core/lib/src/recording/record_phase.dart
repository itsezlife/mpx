import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/recording/record_picture.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';
import 'package:mpx_core/src/sound/sound_verdict.dart';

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

  /// A copy with the given values replaced.
  LiveRecording copyWith({
    Duration? elapsed,
    double? level,
    List<int>? waveform,
    bool? viewOnce,
    RecordPicture? picture,
  }) => LiveRecording(
    ownerKey: ownerKey,
    kind: kind,
    elapsed: elapsed ?? this.elapsed,
    level: level ?? this.level,
    waveform: waveform ?? this.waveform,
    offersViewOnce: offersViewOnce,
    viewOnce: viewOnce ?? this.viewOnce,
    picture: picture ?? this.picture,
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
      other.picture == picture;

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
  );

  @override
  String toString() =>
      'LiveRecording($ownerKey, ${kind.name}, $elapsed, level: $level, '
      'viewOnce: $viewOnce)';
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
    RecordPicture? picture,
  }) = RecordPhase$Preview;

  /// The recording ends and is handed over.
  const factory RecordPhase.finishing({
    required Object ownerKey,
    required RecordKind kind,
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
  const RecordPhase$Starting({required this.ownerKey, required this.kind});

  @override
  final Object ownerKey;

  @override
  final RecordKind kind;

  @override
  bool operator ==(Object other) =>
      other is RecordPhase$Starting &&
      other.ownerKey == ownerKey &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(RecordPhase$Starting, ownerKey, kind);

  @override
  String toString() => 'RecordPhase.starting($ownerKey, ${kind.name})';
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
    this.picture,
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

  /// The recorded picture of a round video, once it gives frames.
  final RecordPicture? picture;

  @override
  RecordKind get kind => take.kind;

  @override
  bool operator ==(Object other) =>
      other is RecordPhase$Preview &&
      other.ownerKey == ownerKey &&
      other.take == take &&
      other.offersViewOnce == offersViewOnce &&
      other.canRecordOn == canRecordOn &&
      other.picture == picture;

  @override
  int get hashCode => Object.hash(
    RecordPhase$Preview,
    ownerKey,
    take,
    offersViewOnce,
    canRecordOn,
    picture,
  );

  @override
  String toString() => 'RecordPhase.preview($ownerKey, $take)';
}

/// See [RecordPhase.finishing].
final class RecordPhase$Finishing extends RecordPhase {
  /// Creates the phase.
  const RecordPhase$Finishing({required this.ownerKey, required this.kind});

  @override
  final Object ownerKey;

  @override
  final RecordKind kind;

  @override
  bool operator ==(Object other) =>
      other is RecordPhase$Finishing &&
      other.ownerKey == ownerKey &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(RecordPhase$Finishing, ownerKey, kind);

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
