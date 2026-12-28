/// Tells when the phone is at the ear, for what plays or records and for a
/// surface where raising it starts something.
///
/// There is one per app. The arbiter it is given to (`PolicySoundArbiter`)
/// owns it, says what the ear may do now ([use]) and moves the sound; a host
/// says which surface is in front ([enter], [leave]) and hears of a raise
/// there. Nothing is read while neither needs it.
///
/// ## Contract
///
/// - With [RaiseUse.none] the phone is never at the ear.
/// - [isAtEar] has changed when an ear listener is called, and a surface is
///   told after them.
/// - A surface is told of one raise once, and of its end only when it was told
///   of the raise.
/// - After [dispose] nothing is told.
///
/// `RaiseDetectorContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class RaiseDetector {
  /// Whether the phone is at the ear and may be used there.
  bool get isAtEar;

  /// Calls [listener] when [isAtEar] changes.
  void addEarListener(void Function() listener);

  /// Undoes [addEarListener].
  void removeEarListener(void Function() listener);

  /// What the ear is for from now on. The arbiter's to call.
  void use(RaiseUse use);

  /// [surface] came to the front: it is told of raises, and what plays follows
  /// the ear over it. The one that entered last is in front.
  void enter(RaiseSurface surface);

  /// [surface] is no longer in front: covered, closed, or the app left the
  /// foreground. One that did not enter is ignored.
  void leave(RaiseSurface surface);

  /// Reads nothing more. The arbiter's to call. Idempotent.
  Future<void> dispose();
}

/// What the phone at the ear is for.
enum RaiseUse {
  /// Nothing: something else sounds, a headset is on, a call goes on, or the
  /// user switched it off.
  none,

  /// What plays, or is paused, is heard there.
  listen,

  /// What was started there records.
  record,

  /// Nothing sounds: the surface in front may start something.
  start,
}

/// Where raising the phone starts something: a conversation on the screen.
final class RaiseSurface {
  /// Creates a surface.
  const RaiseSurface({
    required this.mayStart,
    required this.onRaised,
    this.onLowered,
  });

  /// Whether a raise may start something now: nothing is being written or
  /// edited, nothing covers it, its user may record there. Asked with every
  /// reading while the phone is near.
  final bool Function() mayStart;

  /// The phone was raised with nothing playing. The host starts one of two
  /// things: the first message nobody listened to yet, or, when there is none,
  /// a recording, not before [recordAfter] passed. Either is heard, or
  /// records, at the ear.
  final void Function(Duration recordAfter) onRaised;

  /// The phone left the ear after [onRaised]. The arbiter pauses what plays
  /// there and ends what records; only what the host has not started yet is
  /// left to it.
  final void Function()? onLowered;
}
