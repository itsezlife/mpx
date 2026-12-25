import 'package:mpx_core/mpx_core.dart';

/// The player's diagnostics operations, category `player`.
///
/// | Op | Level | Fields |
/// | --- | --- | --- |
/// | [frameNotRead] | warning | `milliseconds` (the time asked for), `exact` |
///
/// A read that was given up reports nothing: nobody waits for it. How players
/// themselves come and go is in `PlayerDiagnostics`.
enum PlayerOp implements DiagnosticOp {
  /// The platform read no frame of a video; the caller got the failure.
  frameNotRead;

  @override
  String get category => 'player';
}
