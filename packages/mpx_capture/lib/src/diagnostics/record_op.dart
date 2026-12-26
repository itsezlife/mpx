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

  /// The platform would not close a microphone that is over (warning).
  microphoneNotFreed;

  @override
  String get category => 'record';
}
