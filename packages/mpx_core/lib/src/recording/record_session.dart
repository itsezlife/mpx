import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/recording/record_phase.dart';
import 'package:mpx_core/src/recording/record_seams.dart';
import 'package:mpx_core/src/recording/record_skin_policy.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';

/// Something a recording did that may be heard or felt. It names no sound:
/// whoever listens decides.
enum RecordCue {
  /// Recording began.
  started,

  /// Recording began with the phone raised to the ear.
  raised,

  /// The recording goes on by itself now.
  locked,

  /// The recording was paused.
  paused,

  /// The recording goes on after a pause or from its preview.
  resumed,

  /// The recording ended into its preview.
  stopped,

  /// The take was handed over.
  sent,

  /// The recording was thrown away.
  cancelled,

  /// The take in the preview was thrown away.
  previewDeleted,

  /// The recording was too short to keep.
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
/// - An intent the phase does not take is ignored. While the phase is
///   finishing every intent is, so a take is handed over once.
/// - A refusal is the phase refused, then idle in the same turn.
/// - Pausing and going on append to one take; going on is always locked.
/// - View once is off at each fresh [start] and kept from then on. It is
///   taken only where the phase offers it.
/// - The take a sender or a store gets has the session's trim and view once.
///   One the sender did not take is in its preview again.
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

  /// Starts recording what idle's kind says, for [ownerKey]. [raised] when
  /// the phone at the ear started it. False when the session is not idle.
  bool start(Object ownerKey, {bool raised = false});

  /// Lets a held recording go on by itself. While starting it is locked once
  /// it records.
  void lock();

  /// Pauses a recording.
  void pause();

  /// Goes on from a pause or from the preview, locked.
  void resume();

  /// Ends a recording into its preview.
  void stopToPreview();

  /// Sends a recording, or the take in the preview, if the host's
  /// [RecordRules.maySend] lets it.
  void send();

  /// Throws the recording or the take away.
  void cancel();

  /// Makes [kind] the next recording's, in idle only, and remembers it for
  /// [ownerKey].
  void switchKind(Object ownerKey, RecordKind kind);

  /// Keeps only [range] of the take in the preview; null keeps all of it.
  void trim(RecordTrim? range);

  /// Lets the recording be opened only once, or freely, from a locked
  /// recording on.
  void setViewOnce({required bool viewOnce});

  /// [ownerKey] comes on screen: the take kept for it is in the preview
  /// again, and idle has the kind it last recorded. Ignored unless idle.
  Future<void> restore(Object ownerKey);

  /// [ownerKey] is about to leave the screen. By the platform's rule its
  /// recording is kept as a take in the store, or the answer is to ask.
  RecordLeave leave(Object ownerKey);

  /// Ends everything; a recording under way is thrown away. Idempotent.
  Future<void> dispose();
}
