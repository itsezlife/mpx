import 'dart:async';

import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_core/mpx_core.dart';

/// The claim of one opening of a microphone or a camera with sound.
///
/// A capture has the sound or it has not: every verdict that does not let it
/// record takes it, for good. Who records again files anew.
final class CaptureClaim {
  /// Creates a claim that is not filed. [onTaken] is told each time a verdict
  /// takes the sound, also before it was given.
  CaptureClaim(this._onTaken) {
    _granted.future.ignore();
  }

  /// What a capture fails with whose sound was taken.
  static const CaptureFailed interrupted = CaptureFailed(
    'the sound was taken',
    code: CaptureFailed.interrupted,
  );

  final void Function(CaptureException reason) _onTaken;
  final Completer<void> _granted = Completer<void>();
  SoundHandle? _handle;

  /// Completes once the sound may be captured, or fails with why not.
  Future<void> get granted => _granted.future;

  /// Files [claim] with [arbiter]; null needs no leave and is granted.
  void file(SoundArbiter arbiter, SoundClaim? claim) {
    if (claim == null) return _granted.complete();
    final handle = _handle = arbiter.file(claim, onVerdict: _onVerdict);
    _onVerdict(handle.verdict);
  }

  void _onVerdict(SoundVerdict verdict) {
    switch (verdict) {
      case SoundVerdict$GoOn(playing: true) || SoundVerdict$GoOnAtLevel():
        if (!_granted.isCompleted) _granted.complete();
      case SoundVerdict$Refused(:final reason):
        _take(CaptureRefused(reason));
      case SoundVerdict$Pause() ||
          SoundVerdict$Stop() ||
          SoundVerdict$GoOn(playing: false):
        _take(interrupted);
      case SoundVerdict$Wait():
        break;
    }
  }

  void _take(CaptureException reason) {
    _onTaken(reason);
    if (!_granted.isCompleted) _granted.completeError(reason);
  }

  /// Ends a wait for [granted] with [CaptureCancelled].
  void cancel() {
    if (!_granted.isCompleted) _granted.completeError(const CaptureCancelled());
  }

  /// Gives the sound up, once the device is closed.
  void giveUp() => _handle
    ?..answer(SoundAnswer.done)
    ..dispose();
}
