import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/player/player_op.dart';

/// Brings something outside the app to what was asked for last: runs its job,
/// and once more when it was asked again meanwhile.
///
/// A job that fails has nothing to work with (no bus, no such service); the
/// next time it is asked it tries again.
final class Settling {
  /// Creates one over [_job], which reads what is wanted as it runs.
  Settling(this._job);

  final Future<void> Function() _job;
  Future<void>? _running;
  bool _isAsked = false;

  /// Ends once nothing is left to do.
  Future<void> get settled => _running ?? Future.value();

  /// Asks for the job.
  void ask() {
    _isAsked = true;
    _running ??= _run();
  }

  Future<void> _run() async {
    // What is asked for in one go is done in one.
    await null;
    while (_isAsked) {
      _isAsked = false;
      try {
        await _job();
      } on Object catch (error, stackTrace) {
        // The bus client throws texts, too.
        MpxDiagnostics.current.emit(
          MpxEventLevel.warning,
          PlayerOp.panelNotShown,
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    _running = null;
  }
}
