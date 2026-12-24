import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/edit/adjust_part.dart';
import 'package:mpx_core/src/edit/adjust_support.dart';

/// The colour changes a player draws into the frames it shows.
///
/// The chain itself is there for the player's whole life, put in before its
/// first frame; only the values change. Platforms cannot take a new list of
/// effects in the middle of playback, but they read a value on every frame.
///
/// Implemented by the player package; a preview of an edited video is the
/// same chain the export runs, so the two match.
///
/// `VideoEffectChainContract` (in `testing.dart`) holds every implementation
/// to this.
abstract interface class VideoEffectChain {
  /// What it draws; the same for its whole life.
  AdjustSupport get support;

  /// What the frames are drawn with, [support] already applied; null, the
  /// start value, for untouched frames.
  ValueListenable<AdjustPart?> get adjust;

  /// Draws the coming frames with [adjust], or untouched when null or without
  /// a change. What lies outside [support] is left out, not refused.
  ///
  /// It may be called for every move of a slider. While the video plays the
  /// next frame shows it. While it is paused the picture may stay as it was:
  /// the editor then reads the frame untouched and draws it itself. Every
  /// frame after that one, played or sought, has it: none that was drawn ahead
  /// with an older value is shown.
  void setAdjust(AdjustPart? adjust);
}
