import 'package:mpx_core/src/sound/sound_claim.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';
import 'package:mpx_core/src/sound/sound_output.dart';
import 'package:mpx_core/src/sound/sound_verdict.dart';

/// The one owner of an app's sound: whatever sounds or records files a claim
/// here and does what the verdict says.
///
/// A participant does three things only: it files ([file]), it answers
/// ([SoundHandle.answer]) and it disposes ([SoundHandle.dispose]). It never
/// touches the platform's sound state and never learns which platform it is
/// on.
///
/// ## Contract
///
/// - A claim sounds only once its verdict is [SoundVerdict.goOn] or
///   [SoundVerdict.goOnAtLevel].
/// - A claim that displaces a holder waits until that holder has answered, or
///   is disposed.
/// - A claim that cannot be granted gets [SoundVerdict.refused] with a typed
///   reason. Nothing is thrown.
/// - A passing claim ([SoundKind.isPassing]) is never a holder and never
///   pauses or ends one.
/// - [holders] changes, and its listeners hear of it, exactly when a claim
///   starts or stops holding.
/// - Single-threaded, on the UI isolate. A participant may file, answer and
///   dispose from inside a callback.
/// - A verdict to go on may be told again although it stands: something paused
///   the claim's output meanwhile ([SoundHandle.outputId]), and it is to sound
///   on.
///
/// `SoundArbiterContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class SoundArbiter {
  /// Files [claim]. Read [SoundHandle.verdict] of the handle first; every
  /// later verdict goes to [onVerdict].
  ///
  /// [onOutput] is told each time the claim's [SoundHandle.output] changes,
  /// as when the phone comes to the ear.
  SoundHandle file(
    SoundClaim claim, {
    void Function(SoundVerdict verdict)? onVerdict,
    void Function(SoundOutput output)? onOutput,
  });

  /// Who sounds now: the claims that hold the sound, the newest last. A
  /// paused holder is among them. Unmodifiable.
  List<SoundClaim> get holders;

  /// Calls [listener] after each change of [holders].
  void addHoldersListener(void Function() listener);

  /// Stops calling [listener] on changes of [holders].
  void removeHoldersListener(void Function() listener);

  /// Whether a holder has the microphone open now. A holder that answered
  /// [SoundAnswer.silent] has not.
  bool get microphoneRecords;

  /// Calls [listener] after each change of [microphoneRecords].
  void addMicrophoneListener(void Function() listener);

  /// Stops calling [listener] on changes of [microphoneRecords].
  void removeMicrophoneListener(void Function() listener);

  /// Whether another app plays, as far as the platform tells.
  bool get otherAppPlays;

  /// Calls [listener] after the platform's sound service was lost and
  /// everything was set up again: samples and players opened in it have to
  /// be opened anew.
  void addResetListener(void Function() listener);

  /// Stops calling [listener] after a reset.
  void removeResetListener(void Function() listener);
}

/// A claim that was filed.
abstract interface class SoundHandle {
  /// What was filed.
  SoundClaim get claim;

  /// The verdict that stands. The last one it had once [isOver].
  SoundVerdict get verdict;

  /// Where the claim is heard, the phone at the ear included.
  SoundOutput get output;

  /// What the claim sounds through, by the id the platform side gave it when
  /// it was made known there, or null.
  ///
  /// With it the platform can pause the claim by itself as an event comes, for
  /// the moment the UI isolate is too busy ([SoundReflexHands]). The verdict
  /// follows as ever, and whoever filed the claim never takes such a pause for
  /// its user's.
  int? get outputId;
  set outputId(int? id);

  /// Whether the claim is over: refused, stopped and answered, or disposed.
  bool get isOver;

  /// Says that the standing verdict is carried out.
  ///
  /// It has to follow a [SoundVerdict.pause] and a [SoundVerdict.stop]: the
  /// next claim waits for it. A participant told to fade may answer as the
  /// fade starts.
  ///
  /// It may also be given on its own: [SoundAnswer.silent] when the user
  /// pauses, which cancels a return the arbiter would have made, and
  /// [SoundAnswer.done] when a holder that may go on sounds again, and
  /// [SoundAnswer.refused] when its player was not let sound. A holder
  /// whose verdict is a pause does not sound again by answering; it files
  /// anew.
  void answer(SoundAnswer answer);

  /// Gives the claim up. Idempotent. No verdict follows.
  void dispose();
}
