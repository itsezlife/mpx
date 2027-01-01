import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/recording/record_phase.dart';
import 'package:mpx_core/src/recording/record_seams.dart';
import 'package:mpx_core/src/recording/record_skin_policy.dart';
import 'package:mpx_core/src/recording/record_speech.dart';
import 'package:mpx_core/src/recording/record_speech_policy.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';
import 'package:mpx_core/src/speech/spoken_language.dart';

/// Something a recording did that may be heard or felt. It names no sound:
/// whoever listens decides.
enum RecordCue {
  /// Recording or dictation began.
  started,

  /// Recording began with the phone raised to the ear.
  raised,

  /// The recording goes on by itself now.
  locked,

  /// The recording or the dictation was paused.
  paused,

  /// It goes on after a pause or from its preview.
  resumed,

  /// The recording ended into its preview, or the dictation into its text.
  stopped,

  /// The take or the text was handed over.
  sent,

  /// The recording or the dictation was thrown away.
  cancelled,

  /// The take in the preview was thrown away.
  previewDeleted,

  /// The recording was too short to keep, or nothing was said.
  tooShort,

  /// The recording was refused.
  refused,

  /// The kind was switched.
  kindSwitched,
}

/// What [RecordSession.leave] answers.
enum RecordLeave {
  /// Nothing of the owner is lost: go.
  mayLeave,

  /// The recording would be lost: ask, then [RecordSession.cancel] or stay.
  asksToDiscard,

  /// The recording would stop and be kept: ask, then leave without `mayAsk`,
  /// or stay.
  asksToPause,
}

/// The one recording of an app, without a widget: intents in, a phase out.
///
/// A control draws [phase] and calls the intents; it needs nothing of the
/// recorder behind them. An owner key says whose recording it is. The host
/// chooses it, the session only compares it.
///
/// ## Contract
///
/// - There is one recording at a time: [start] answers false while another
///   is under way, and changes nothing.
/// - A recording that is sent or stopped while it still starts was too short:
///   it is dropped, and the phase is idle at once.
/// - A start says how far it is (`RecordPhase.starting`'s `step`), forward only:
///   checking in the turn of [start], asking while the system is known to ask the
///   person, opening once access is there. An answer that comes after the start
///   was taken back starts nothing.
/// - The camera of a round is described from the start on where it is known
///   before it is open, and its recording begins as described. Where it is not
///   known it is absent.
/// - An intent the phase does not take is ignored. While the phase is
///   finishing every intent is, so a take is handed over once. The one
///   exception is a wait for last words (`RecordPhase.finishing`'s `speech`),
///   which takes [skipLastWords], [cancel], [pickLanguage] and [leave].
/// - A refusal is the phase refused, then idle in the same turn. When going on
///   is refused nothing is lost: refused is followed by what it was before.
/// - The camera of a round is changed and lit while it records, one change at a
///   time. Its light is out after a pause and the end, and after a change
///   unless the platform's goes on with the other camera. A change that
///   fails leaves the camera and the recording as they were.
/// - Pausing and going on append to one take; going on is always locked, and
///   at once. A pause or a stop while the microphone is still opening takes it
///   back.
/// - A take of a recorder that cannot go on after it says so in its preview
///   (`canRecordOn`): there a resume is ignored.
/// - A take is cut only where its preview offers it (`trimRules`), and as those
///   rules allow: a range that is too short is widened.
/// - A preview is heard through [playPreview], [pausePreview] and
///   [seekPreview]; its `playback` says how. It plays the kept part only and is
///   paused at the end of it. A play that is refused leaves it paused with the
///   reason: the phase does not turn refused, and no cue is told.
/// - A preview that ends, whichever way, is silent.
/// - A stop is paused until its take is there; what is asked meanwhile holds.
/// - A session may write the take of its preview to the store before the owner
///   leaves. It is gone from there once the take is.
/// - View once is off at each fresh [start] and kept from then on. It is
///   taken only where the phase offers it.
/// - The take a sender or a store gets has the session's trim and view once.
///   One the sender did not take is in its preview again.
/// - A dictation records no voice and writes no file. Its text is in the phase,
///   and goes to the host's [RecordTextSink] when it ends. What was said is
///   lost by [cancel] only: a dictation whose microphone is taken is paused, and
///   one that fails or whose owner leaves keeps its text. Where a text may not
///   go into the field ([RecordSpeechPolicy.keepsText]), one that is let go or
///   left is thrown away, and one that fails is paused with its text.
/// - The end of a dictation, and a text that goes in place of a take, are
///   finishing until the last words are there, however late a model loads. A
///   recogniser that stands still while it should write has broken down
///   ([RecordSpeechPolicy.stalledAfter]). An owner that leaves does not end the
///   wait: it goes on without a phase, and the session is free.
/// - A text that lacks its end is never sent unseen. When the recogniser breaks
///   down in the wait, the phase is refused with its reason, and then what it
///   was before, or idle with the text in the field. A take in which no word
///   was found is in its preview again.
/// - A take whose last words are still to come is in its preview at once, and
///   they come there.
/// - A recogniser that fails never touches a voice: the recording goes on, and
///   its take is whole.
/// - A session without the host's [RecordSpeech] offers no dictation, writes
///   no voice down, and ignores the intents for them.
/// - A cue is told with the phase it belongs to already in place.
/// - After [dispose] nothing changes and nothing is told.
///
/// `RecordSessionContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class RecordSession {
  /// Where the session is.
  ValueListenable<RecordPhase> get phase;

  /// What happened, for sounds and haptics. A broadcast stream.
  Stream<RecordCue> get cues;

  /// The platform's answers for a skin.
  RecordSkinPolicy get skin;

  /// How long a recording of [kind] may be, the same in every phase; null for
  /// any length.
  Duration? longestOf(RecordKind kind);

  /// Starts recording what idle's kind says, for [ownerKey]. [raised] when
  /// the phone at the ear started it. False when the session is not idle.
  bool start(Object ownerKey, {bool raised = false});

  /// What a control offers of dictation for [ownerKey] now.
  RecordDictationOffer dictationFor(Object ownerKey);

  /// Tells when an answer of [dictationFor] may have changed; null when it
  /// never does.
  Listenable? get dictationChanges;

  /// Starts to write down what is said, for [ownerKey]. In idle it is held, as
  /// after [start]; a held or starting voice of the same owner is thrown away
  /// for it, and it is locked at once. False, and nothing done, in every other
  /// phase and while [dictationFor] offers nothing.
  bool dictate(Object ownerKey);

  /// Ends a dictation: its text goes to the owner's field. In a preview, puts
  /// what is written down of the take there and throws the voice away; ignored
  /// there when nothing is written and nothing more is to come, and where
  /// [RecordSpeechPolicy.keepsText] is false.
  void keepText();

  /// As [keepText], with the text sent and not kept. A text that was not taken
  /// is in its dictation or its preview again.
  void sendText();

  /// Ends the wait for last words: what is written by now goes where it was
  /// to go. Ignored when nothing waits.
  void skipLastWords();

  /// Has what is being said written down in [language] alone, from the start
  /// of this sound on; null tells it from the sound again. Ignored unless a
  /// text is being written, or still waited for.
  void pickLanguage(SpokenLanguage? language);

  /// Lets a held recording or dictation go on by itself. While starting it is
  /// locked once it runs.
  void lock();

  /// Pauses a recording or a dictation.
  void pause();

  /// Goes on from a pause or from a preview that can be recorded on, locked.
  void resume();

  /// Ends a recording into its preview.
  void stopToPreview();

  /// Sends a recording, or the take in the preview, if the host's
  /// [RecordRules.maySend] lets it.
  void send();

  /// Throws the recording, the take or the dictation away. While the last words
  /// of a take's text are waited for, it goes back to the preview and nothing
  /// is lost.
  void cancel();

  /// Makes [kind] the next recording's, in idle only, and remembers it for
  /// [ownerKey].
  void switchKind(Object ownerKey, RecordKind kind);

  /// Changes a round that records to the other camera, where its `camera` says
  /// that it can.
  void switchCamera();

  /// Turns the light of a round that records on or off, where its `camera` has
  /// one.
  void setFlash({required bool on});

  /// The fingers of a pinch are [scale] times as far apart as when it began:
  /// the camera of a round that records comes nearer by the platform's rule,
  /// where it can. A change of the camera and a pause put it back.
  void zoom(double scale);

  /// The pinch is over: the camera goes back to its own width.
  void endZoom();

  /// Keeps only [range] of the take in the preview; null keeps all of it.
  ///
  /// Not [settled] while a finger still holds a handle: the preview is paused,
  /// and what it does after is the platform's rule.
  void trim(RecordTrim? range, {bool settled = true});

  /// Plays the take in the preview, from its start when it stands at the end.
  void playPreview();

  /// Pauses the preview where it is.
  void pausePreview();

  /// Moves the preview to [position] in the whole take, held inside the kept
  /// part. Not [settled] while a finger still moves it: the preview is paused,
  /// and goes on after if it played.
  void seekPreview(Duration position, {bool settled = true});

  /// Lets the recording be opened only once, or freely, from a locked
  /// recording on.
  void setViewOnce({required bool viewOnce});

  /// [ownerKey] comes on screen: the take kept for it is in the preview
  /// again, and idle has the kind it last recorded. Ignored unless idle.
  Future<void> restore(Object ownerKey);

  /// [ownerKey] is about to leave the screen. By the platform's rule its
  /// recording is kept as a take in the store, or the answer is to ask and
  /// nothing changes.
  ///
  /// Without [mayAsk] the owner leaves whatever the answer, as when its screen
  /// is gone already: the recording is kept, or thrown away where the platform
  /// keeps none, and the answer is [RecordLeave.mayLeave].
  RecordLeave leave(Object ownerKey, {bool mayAsk = true});

  /// Ends everything; a recording under way is thrown away. One its user had
  /// ended already, or had sent and the host has not answered for, is kept in the
  /// store where the platform keeps takes. Idempotent.
  Future<void> dispose();
}
