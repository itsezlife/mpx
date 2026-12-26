import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/backend/picture_in_picture.dart';
import 'package:mpx_player/src/frames/player_frame_reader.dart';
import 'package:mpx_player/src/player/player_state.dart';

/// Makes the engines of one platform: Media3 on Android, AVPlayer on Apple, a
/// fake in tests.
///
/// The seam between the pool and native playback. The pool decides which
/// players hold an engine and when; a backend only creates them. Contract
/// suite: `PlayerEngineContract` in `testing.dart`.
abstract interface class PlayerBackend {
  /// A new engine for [key], idle until `PlayerEngine.prepare`.
  ///
  /// The engine reads the media's bytes itself, by [key], through the bytes
  /// cache's reader of ranged resources; the pool hands it nothing else.
  ///
  /// With [withEffects] it is made with an effect chain that draws what
  /// [effects] says, untouched until `PlayerEngine.setAdjust`. The chain is
  /// in place before the first frame and for the engine's whole life: platforms
  /// cannot put one into a running player. Without it the engine draws and
  /// costs what one of a platform without chains does.
  PlayerEngine create(MediaKey key, {bool withEffects = false});

  /// What the effect chain of its engines draws; [AdjustSupport.none] where
  /// the platform has no chain, and then no engine is asked for one.
  AdjustSupport get effects;

  /// Single frames of [key]'s media, read beside its engines and without
  /// their effects: what a chain is given, so a frame read and then drawn with
  /// the same formulas is the one a chain shows. Never fails
  /// itself: a source that cannot be read fails the requests. Whoever opened
  /// it releases it.
  PlayerFrameReader openFrames(MediaKey key);

  /// The arbiter of a pool that is given none: one for an app whose only sound
  /// is these videos. Made the first time it is asked for, and never in an app
  /// that has an arbiter of its own and gives it to its pool.
  SoundArbiter get arbiter;

  /// The platform's picture in picture for this backend's engines;
  /// [NoPictureInPicture] where the platform has none.
  PictureInPicture get pictureInPicture;
}

/// One native player: a decoder, a buffer and a texture its frames land in.
///
/// Commands return at once and their effect shows in [state]. A command the
/// engine cannot take yet (a seek while preparing) is kept and applied when it
/// can, so the caller never orders its calls around the phases.
///
/// Every call is on the UI isolate. After [dispose] the engine is silent:
/// commands do nothing and [state] no longer changes.
abstract interface class PlayerEngine {
  /// The engine's state; see [PlayerState]. Starts idle with the default
  /// settings.
  ValueListenable<PlayerState> get state;

  /// What the platform knows the engine's sound by, or null until it has one:
  /// the id of its output there, which a claim carries
  /// (`SoundHandle.outputId`). It is there once [state] has left
  /// [PlayerPhase.preparing].
  ///
  /// Through it the platform pauses the sound by itself as a system event
  /// comes. The playhead stands then and [PlayerState.playing] stays: it is
  /// what the host asked for. [pause] or [play] follows, and [play] has it
  /// sound again.
  int? get soundOutput;

  /// The playhead now, read when painting. Between the engine's own reports a
  /// backend extrapolates it from the last report, the time since and the
  /// speed, so a read per frame costs no platform call. While it plays it
  /// never steps back or jumps ahead between reads; a seek, a pause and a
  /// loop's wrap move it at once.
  Duration get position;

  /// Opens the media, fills the first buffer and creates the texture, starting
  /// at [startAt]. Phases: idle, preparing, then ready (or failed). Preparing
  /// a prepared engine does nothing.
  void prepare({Duration startAt = Duration.zero});

  /// Plays once it can; sets [PlayerState.playing]. Playing at the end of a
  /// pass that does not loop starts again from the beginning.
  void play();

  /// Stops advancing; clears [PlayerState.playing].
  void pause();

  /// Moves the playhead to [position], clamped to the media.
  ///
  /// It is called with every move of a finger, faster than frames are decoded.
  /// The last place counts: those before it may be left out, and never come
  /// after it. While paused a seek that is under way shows its frame before the
  /// next begins, or nothing would show until the finger rests; one that never
  /// ends blocks neither the next nor [play], which goes on from the last
  /// place.
  void seekTo(Duration position);

  /// Sets the playback rate; positive.
  void setSpeed(double speed);

  /// Sets whether a pass that ends starts again.
  void setLooping({required bool looping});

  /// Sets the audio volume, 0 to 1.
  void setVolume(double volume);

  /// Draws the coming frames with [adjust], or untouched when null. Only an
  /// engine created with an effect chain does; any other ignores it.
  ///
  /// Before [prepare] it is what the first frame is drawn with. While paused
  /// the frame shown may stay as it is; a seek shows the new one with it.
  void setAdjust(AdjustPart? adjust);

  /// Releases the decoder, the buffer and the texture. Idempotent.
  void dispose();
}
