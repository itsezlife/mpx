import 'package:mpx_core/mpx_core.dart';

/// Single frames of one media of a `PlayerBackend`, read beside its players:
/// the core's [VideoFrameReader], owned by whoever opened it
/// (`PlayerPool.openFrames`).
///
/// It decodes on its own and moves no player. It holds the source and a
/// decoder until [release].
abstract interface class PlayerFrameReader implements VideoFrameReader {
  /// Ends every request without a frame and lets the source go. Idempotent.
  void release();
}
