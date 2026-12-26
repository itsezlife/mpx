import 'package:meta/meta.dart';
import 'package:mpx_core/src/sound/sound_arbitration_policy.dart';
import 'package:mpx_core/src/sound/sound_holding_policy.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';
import 'package:mpx_core/src/sound/sound_output.dart';

/// The platform side of the sound arbiter: it applies what the arbiter
/// decided and reports what the system did, in one vocabulary for every
/// platform.
///
/// Nothing else in the app touches the platform's sound state. A side works
/// on its own queue, never on the UI thread.
///
/// ## Contract
///
/// - [apply] never throws: a platform that does not give the sound answers
///   [SoundApplied.failed].
/// - Applying the decision that already stands is harmless and answers
///   [SoundApplied.done].
/// - Decisions are applied in the order given; the arbiter gives the next one
///   once the last is answered.
/// - The end of a lasting event ([SoundSystemEvent.isLasting]) is reported
///   once, after its beginning. An event that ends with the sound lost is
///   [SoundSystemEvent.lostForGood], then the end.
/// - Nothing is reported after [dispose], and [apply] then answers
///   [SoundApplied.failed].
///
/// `SoundHandsContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class SoundHands {
  /// Makes the platform's sound state what [decision] says.
  Future<SoundApplied> apply(SoundDecision decision);

  /// What the system reports. A broadcast stream.
  Stream<SoundSignal> get signals;

  /// Gives the platform's sound back and reports nothing more. Idempotent.
  Future<void> dispose();
}

/// [SoundHands] that can be told ahead what to do when an event comes, for
/// the moment the UI isolate is too busy to decide in time.
///
/// Off until [arm] is called. The arbiter calls it from its table for the
/// claims that have an output's id (`SoundHandle.outputId`). What is armed says
/// only what pauses at once; the event is reported as ever, and the verdict
/// that follows stands.
abstract interface class SoundReflexHands implements SoundHands {
  /// From now on [pauses] names, for each event, the outputs that pause on the
  /// platform side as it begins, before it is told. It replaces all that was
  /// armed and stays until the next call; an empty map arms nothing.
  ///
  /// An output's id is what the platform side gave it when it was made known
  /// there. An id nobody has is left out.
  Future<void> arm(Map<SoundSystemEvent, Set<int>> pauses);
}

/// How applying a [SoundDecision] went.
enum SoundApplied {
  /// The platform is as decided.
  done,

  /// The platform did not give the sound. A normal outcome.
  failed,
}

/// What the platform's sound state has to be.
@immutable
sealed class SoundDecision {
  const SoundDecision();

  /// The app sounds or records.
  const factory SoundDecision.hold({
    required List<SoundKind> kinds,
    required SoundStance stance,
    SoundOutput output,
    SoundInput? input,
    bool outlivesScreen,
    bool outlivesForeground,
    bool watchesNear,
    bool pausesOtherTabs,
  }) = SoundDecision$Hold;

  /// Nothing holds the sound.
  const factory SoundDecision.rest(SoundResting resting) = SoundDecision$Rest;
}

/// See [SoundDecision.hold].
final class SoundDecision$Hold extends SoundDecision {
  /// Creates the decision.
  const SoundDecision$Hold({
    required this.kinds,
    required this.stance,
    this.output = const SoundOutput.system(),
    this.input,
    this.outlivesScreen = false,
    this.outlivesForeground = false,
    this.watchesNear = false,
    this.pausesOtherTabs = false,
  });

  /// The kinds that sound, the newest last. Never empty.
  final List<SoundKind> kinds;

  /// What happens to other apps' sound.
  final SoundStance stance;

  /// Where the newest is heard.
  final SoundOutput output;

  /// The microphone that records, or null when none does.
  final SoundInput? input;

  /// Whether the sound goes on while the screen is off.
  final bool outlivesScreen;

  /// Whether the sound goes on in the background.
  final bool outlivesForeground;

  /// Whether the phone at the ear matters now, so the sensor is worth
  /// running.
  final bool watchesNear;

  /// Whether the app's other tabs and windows pause.
  final bool pausesOtherTabs;

  @override
  bool operator ==(Object other) {
    if (other is! SoundDecision$Hold || other.kinds.length != kinds.length) {
      return false;
    }
    for (var i = 0; i < kinds.length; i++) {
      if (other.kinds[i] != kinds[i]) return false;
    }
    return other.stance == stance &&
        other.output == output &&
        other.input == input &&
        other.outlivesScreen == outlivesScreen &&
        other.outlivesForeground == outlivesForeground &&
        other.watchesNear == watchesNear &&
        other.pausesOtherTabs == pausesOtherTabs;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(kinds),
    stance,
    output,
    input,
    outlivesScreen,
    outlivesForeground,
    watchesNear,
    pausesOtherTabs,
  );

  @override
  String toString() =>
      'SoundDecision.hold(${[for (final kind in kinds) kind.name]}, '
      '${stance.name}, $output, input: $input, screen: $outlivesScreen, '
      'foreground: $outlivesForeground, near: $watchesNear, '
      'tabs: $pausesOtherTabs)';
}

/// See [SoundDecision.rest].
final class SoundDecision$Rest extends SoundDecision {
  /// Creates the decision.
  const SoundDecision$Rest(this.resting);

  /// The state to return to.
  final SoundResting resting;

  @override
  bool operator ==(Object other) =>
      other is SoundDecision$Rest && other.resting == resting;

  @override
  int get hashCode => Object.hash(SoundDecision$Rest, resting);

  @override
  String toString() => 'SoundDecision.rest(${resting.name})';
}

/// Something the platform side reports.
@immutable
sealed class SoundSignal {
  const SoundSignal();

  /// [event] happened, or began when it lasts. [paused] are the outputs the
  /// platform side paused by itself; see [SoundReflexHands].
  const factory SoundSignal.began(SoundSystemEvent event, {Set<int> paused}) =
      SoundSignal$Began;

  /// The lasting [event] ended.
  const factory SoundSignal.ended(SoundSystemEvent event) = SoundSignal$Ended;

  /// The phone came to the ear ([near]) or left it.
  const factory SoundSignal.near({required bool near}) = SoundSignal$Near;

  /// A headset is [connected], or no longer is.
  const factory SoundSignal.headset({required bool connected}) =
      SoundSignal$Headset;
}

/// See [SoundSignal.began].
final class SoundSignal$Began extends SoundSignal {
  /// Creates the signal.
  const SoundSignal$Began(this.event, {this.paused = const {}});

  /// What happened.
  final SoundSystemEvent event;

  /// The outputs that are paused already, by id.
  final Set<int> paused;

  @override
  bool operator ==(Object other) =>
      other is SoundSignal$Began &&
      other.event == event &&
      other.paused.length == paused.length &&
      other.paused.containsAll(paused);

  @override
  int get hashCode =>
      Object.hash(SoundSignal$Began, event, Object.hashAllUnordered(paused));

  @override
  String toString() =>
      'SoundSignal.began(${event.name}${paused.isEmpty ? '' : ', '
                'paused: $paused'})';
}

/// See [SoundSignal.ended].
final class SoundSignal$Ended extends SoundSignal {
  /// Creates the signal.
  const SoundSignal$Ended(this.event);

  /// What ended.
  final SoundSystemEvent event;

  @override
  bool operator ==(Object other) =>
      other is SoundSignal$Ended && other.event == event;

  @override
  int get hashCode => Object.hash(SoundSignal$Ended, event);

  @override
  String toString() => 'SoundSignal.ended(${event.name})';
}

/// See [SoundSignal.near].
final class SoundSignal$Near extends SoundSignal {
  /// Creates the signal.
  const SoundSignal$Near({required this.near});

  /// Whether the phone is at the ear.
  final bool near;

  @override
  bool operator ==(Object other) =>
      other is SoundSignal$Near && other.near == near;

  @override
  int get hashCode => Object.hash(SoundSignal$Near, near);

  @override
  String toString() => 'SoundSignal.near(near: $near)';
}

/// See [SoundSignal.headset].
final class SoundSignal$Headset extends SoundSignal {
  /// Creates the signal.
  const SoundSignal$Headset({required this.connected});

  /// Whether a headset is connected.
  final bool connected;

  @override
  bool operator ==(Object other) =>
      other is SoundSignal$Headset && other.connected == connected;

  @override
  int get hashCode => Object.hash(SoundSignal$Headset, connected);

  @override
  String toString() => 'SoundSignal.headset(connected: $connected)';
}
