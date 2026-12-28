import 'package:mpx_core/mpx_core.dart';

/// The player's diagnostics operations, category `player`.
///
/// | Op | Level | Fields |
/// | --- | --- | --- |
/// | [frameNotRead] | warning | `milliseconds` (the time asked for), `exact` |
/// | [fileNotAsked] | error, warning when ahead | `ahead` (asked for the next item, not its own) |
/// | [pageNotRead] | warning | `towards` (the end of the queue) |
/// | [fileNotOpened] | error | |
/// | [panelNotShown] | warning | |
///
/// A read that was given up reports nothing: nobody waits for it. How players
/// themselves come and go is in `PlayerDiagnostics`.
enum PlayerOp implements DiagnosticOp {
  /// The platform read no frame of a video; the caller got the failure.
  frameNotRead,

  /// The keeper of the files failed when the shared player asked for one. The
  /// item it was to play fails; one that was to be fetched ahead is left.
  fileNotAsked,

  /// The source of a queue failed to give a page.
  pageNotRead,

  /// The native path could not open a file; its player failed.
  fileNotOpened,

  /// The system's panel, or its wake lock, could not be brought to what the
  /// app shows. It is tried again with the next change.
  panelNotShown;

  @override
  String get category => 'player';
}
