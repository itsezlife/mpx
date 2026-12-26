import 'package:mpx_core/mpx_core.dart';

/// The diagnostics operations of the cues, category `cue`. They are the only
/// place a failure shows: nothing of it reaches the caller.
///
/// | Op | Level | Fields |
/// | --- | --- | --- |
/// | [sampleNotLoaded] | warning | `sample` |
/// | [sampleSilent] | debug | `sample`, `reason` |
///
/// `sample` is the asset's key, or `file`: a path may name its user.
enum CueOp implements DiagnosticOp {
  /// A sample could not be read; its next play tries again.
  sampleNotLoaded,

  /// A play made no sound: not loaded yet, silenced by the device's ringer or
  /// quiet mode, not allowed by the arbiter, or not started by the platform.
  sampleSilent;

  @override
  String get category => 'cue';
}
