import 'package:mpx_core/src/diagnostics/mpx_event.dart';

/// The operations of the platform side of the sound arbiter, category
/// `sound`.
enum SoundOp implements DiagnosticOp {
  /// The platform refused a call of the hands with an error (warning; `step`;
  /// the error). The arbiter goes on with what was given.
  handFailed,

  /// The hands were not answered in time, and the sound counts as not given
  /// (warning; `step`).
  handSilent;

  @override
  String get category => 'sound';
}
