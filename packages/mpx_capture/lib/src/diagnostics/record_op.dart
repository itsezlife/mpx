import 'package:mpx_core/mpx_core.dart';

/// What the record session reports when something breaks, category `record`.
/// Its phases tell a person that it did; these tell why.
enum RecordOp implements DiagnosticOp {
  /// A recording or a dictation did not start or go on, for no reason the
  /// session has a name for (error).
  notStarted,

  /// A recording broke down and gave no take (error).
  takeLost,

  /// A take or a text was not taken by the host, by a failure and not by its
  /// answer (warning; `text` for a text). It is in its preview again.
  notSent,

  /// A piece of work in the store or on the files failed (error; `text` for a
  /// text on its way to its field). A take that was to be kept may be lost with
  /// it.
  notKept,

  /// The host's sound processor broke down; the recording goes on without it
  /// (warning).
  processorDropped,

  /// The camera of a round video gives frames (debug; `camera`, `bothOpen` when
  /// the other one is kept open too, `tookMs` since it was asked for, `blackMs`
  /// how long its first frames were black and left out, on Android,
  /// `largestZoom` how near it comes).
  cameraOpened,

  /// A round video went to the other camera and its picture is whole again
  /// (debug; `camera`, `path`: `both` when it was open already, `next` when it
  /// was opened now; `waitedMs` until its first picture, `blackMs` of that its
  /// frames were black, on Android, `drawnFrames` between the two,
  /// `longestGapMs` between two frames of the file).
  cameraChanged,

  /// A pinch brought the camera of a round video nearer and is over (debug;
  /// `camera`, `nearest` the largest zoom it had, `largestZoom` the camera's).
  cameraZoomed,

  /// The platform would not close a microphone that is over (warning).
  microphoneNotFreed;

  @override
  String get category => 'record';
}
