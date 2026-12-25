import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_video_decoder/src/engine/video_engine.dart';
import 'package:mpx_video_decoder/src/paint/video_still_paintable.dart';
import 'package:mpx_video_decoder/src/playback/video_frame_scheduler.dart';

/// A video clip played by the shared clock through a [VideoFrameScheduler].
///
/// Pull-driven, like `PlayingImagePaintable`, and shared by every surface of
/// its entry. It never schedules a timer. A paint that animates adds up how
/// long the clip has played, tells the scheduler ([VideoFrameScheduler.want]),
/// and draws the sprite its lease holds; with no sprite yet, a failed lease or
/// a full pool it draws the first-frame still, so nothing is blank and a late
/// frame keeps the last sprite.
///
/// ## Drawn by the surface
///
/// [sprite] is the lease's current frame, null until one exists. A surface
/// that batches sprites calls [advancePlayback] (the first half of [paint])
/// and then draws [sprite] itself, falling back to [paint] for the still while
/// it is null.
///
/// When the scheduler gave the lease a platform texture, [texture]
/// is it once a first frame was posted, and [sprite] is null: a surface that
/// composites adds a texture layer. A [paint] that no [advancePlayback] of the
/// same time came before is a surface that only has a canvas: it asks the
/// scheduler for a slot, so the frames go back to a page it can draw.
///
/// ## Played time
///
/// The same rule as the Lottie animation: each paint adds how far the clock
/// moved since the previous one (the clock's time leaves out its pauses), and a
/// step larger than [resumeGap], or backwards, adds nothing: the surface did
/// not paint it for that long ("freeze and continue").
///
/// ## Position and seek
///
/// [playbackPosition] is how far into its pass the clip is. [seekPlayback]
/// seeks the clip there ([VideoFrameLease.seekTo]), at once or, without a
/// lease, on the next one: a player that played the same clip hands its
/// position back so the loop goes on from it. The picture it is handed with
/// the position (the player's last frame) shows until the clip has drawn
/// its frame there and, on a texture, until the frames posted since have
/// pushed out any the texture queued before (`VideoFrameLease.hideQueued`),
/// so the seek shows no frame from before it.
///
/// ## Held
///
/// A picture handed with a hold of its entry ([holdPicture]: the frame a
/// surface showed as the hold began) is drawn in place of the clip's frames
/// while the hold is on, on every surface, whatever its texture holds. Let
/// go, it shows until the clip's own frames are on screen again, unless a
/// seek's picture takes its place.
///
/// ## Half frame rate
///
/// A paint at half rate (`AssetPaintContext.frameStepFor` is 2 for the clip's
/// declared rate, which is above 30 fps) tells the scheduler to show only
/// every second decoded frame. A clip that declares no rate plays every frame.
///
/// ## One pass, then a rest frame
///
/// A paint that does not loop plays the clip once. When it has played to its
/// end it holds the rest frame (`AssetPaintContext.restFrame`) and asks for
/// nothing ([isHolding]): the last frame stays in the slot, the first frame is
/// the still (the slot is given back). [restart], or a paint that loops, plays
/// another pass from the first frame. [rewind] does so whatever the pass is
/// at: a surface that plays its own pass (a content preview).
///
/// ## Failure
///
/// A lease whose clip could not be decoded is never asked again: the paintable
/// keeps painting its still.
final class VideoAnimationPaintable extends AssetPaintable {
  /// Creates the paintable of [clip].
  ///
  /// It owns [firstFrame] from now on. [key] names its entry in the
  /// scheduler's pool (one paintable per key). [onDispose] runs once, from
  /// [dispose]: the paintable holds a clip but no engine, so whoever owns the
  /// engine closes the clip there.
  VideoAnimationPaintable({
    required Object key,
    required VideoClip clip,
    required ui.Image firstFrame,
    required VideoFrameScheduler scheduler,
    VoidCallback? onDispose,
    Stream<void>? landed,
    VoidCallback? onLeftScreen,
  }) : _key = key,
       _onLeftScreen = onLeftScreen,
       _clip = clip,
       _still = VideoStillPaintable(firstFrame),
       _scheduler = scheduler,
       _onDispose = onDispose {
    // A clip stalled on its source goes on as soon as bytes land, not at the
    // scheduler's retry.
    _landed = landed?.listen((_) => _lease?.wake());
  }

  StreamSubscription<void>? _landed;
  final VoidCallback? _onLeftScreen;

  /// The largest step of the clock between two paints that counts as time
  /// played; a longer one is a pause that ended.
  static const Duration resumeGap = Duration(milliseconds: 500);

  final Object _key;
  final VideoClip _clip;
  final VideoStillPaintable _still;
  final VideoFrameScheduler _scheduler;
  final VoidCallback? _onDispose;

  VideoFrameLease? _lease;
  Duration _played = Duration.zero;
  Duration? _lastTime;
  // The time of the last advancePlayback: a paint at the same time comes from
  // a surface that composites.
  Duration? _advancedAt;
  // How many passes of the lease were painted looping.
  int _looped = 0;
  bool _holding = false;
  bool _failed = false;
  bool _disposed = false;
  // Where the clip was at the last paint, or was sought to, and a seek that
  // waits for a lease.
  Duration _position = Duration.zero;
  Duration? _seek;
  // The picture a seek was handed, drawn until the clip has drawn its frame
  // there.
  ui.Image? _cover;
  // The picture a hold was handed, drawn while the entry is held, and
  // whether a seek moved the clip away from it since.
  ui.Image? _held;
  bool _heldLeft = false;

  @override
  Duration? get playbackPosition => _position;

  @override
  void seekPlayback(Duration position, {ui.Image? picture}) {
    if (_disposed) {
      picture?.dispose();
      return;
    }
    _position = position;
    _cover?.dispose();
    _cover = picture;
    if (_held != null) _heldLeft = true;
    final lease = _lease;
    if (lease == null || lease.isReleased) {
      _seek = position;
    } else {
      lease
        ..seekTo(position)
        ..hideQueued();
    }
  }

  @override
  void holdPicture(ui.Image? picture) {
    final held = _held;
    final left = _heldLeft;
    _held = picture;
    _heldLeft = false;
    if (picture != null || held == null) {
      held?.dispose();
      return;
    }
    // Released: the held picture shows on until the clip's own frames are
    // on the texture, unless a seek moved the clip away from it (its picture,
    // if any, shows instead). A texture that was off screen may hold frames
    // queued before the hold.
    if (_cover != null || left) {
      held.dispose();
      return;
    }
    _cover = held;
    _lease?.hideQueued();
  }

  // Whether the cover still shows: it goes once the seek's frame is drawn
  // and the texture shows frames posted since.
  bool _keepsCover() {
    final cover = _cover;
    if (cover == null) return false;
    final lease = _lease;
    final live = lease != null && !lease.isReleased;
    final waiting =
        _seek != null || (live && (lease.isSeeking || lease.isPriming));
    if (waiting) return true;
    cover.dispose();
    _cover = null;
    return false;
  }

  // The picture drawn in place of the clip's frames: the hold's, else a
  // seek's or a released hold's until the clip's frame is drawn.
  ui.Image? _picture() => _held ?? (_keepsCover() ? _cover : null);

  @override
  Size get pictureSize => Size(_clip.width.toDouble(), _clip.height.toDouble());

  @override
  AtlasSprite? get sprite => _picture() != null ? null : _lease?.sprite;

  @override
  AssetTexture? get texture => _picture() != null ? null : _lease?.texture;

  /// The first-frame still this paintable draws while it has no frame.
  @override
  AssetPaintable get firstFrame => _still;

  @override
  bool get isAnimated => true;

  @override
  bool get isHolding => _holding;

  // Whether a held surface shows the current frame; carried to every lease.
  bool _keep = false;

  @override
  void keepFrame({required bool keep}) {
    _keep = keep;
    _lease?.kept = keep;
  }

  @override
  bool restart() {
    if (!_holding) return false;
    _beginPass();
    return true;
  }

  // A new lease rewinds the clip (see _beginPass).
  @override
  void rewind() => _beginPass();

  @override
  void playbackResumed() => _lastTime = null;

  // The lease goes now, not at the sweep: the pool is shared by every
  // surface, and the cells that come on screen need it. A clip that comes
  // back takes a new lease that continues the old one: the frame it left on
  // shows at once, and it plays on from there (the scheduler's *Coming
  // back*).
  @override
  void leftScreen() {
    _lease?.releaseUnlessPainted();
    // Its source stops fetching ahead of a clip nobody sees.
    _onLeftScreen?.call();
  }

  void _beginPass() {
    _holding = false;
    _looped = 0;
    _played = Duration.zero;
    _lastTime = null;
    // A new lease rewinds the clip: the pass starts at its first frame.
    _lease?.release();
    _lease = null;
  }

  @override
  void advancePlayback(AssetPaintContext context) {
    _advancedAt = context.time;
    if (context.animate && !_failed) _ask(context, onCanvas: false);
  }

  @override
  void paint(Canvas canvas, Rect rect, AssetPaintContext context) {
    // A surface that advanced this pass composites, and paints only for the
    // still; one that did not only has a canvas and needs the sprite.
    if (_advancedAt != context.time && context.animate && !_failed) {
      _ask(context, onCanvas: true);
    }
    if (_picture() case final cover?) {
      final placed = context.fit.place(
        Size(cover.width.toDouble(), cover.height.toDouble()),
        rect,
      );
      canvas.drawImageRect(
        cover,
        placed.source,
        placed.destination,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, context.opacity),
      );
      return;
    }
    final sprite = this.sprite;
    if (sprite == null) {
      _still.paint(canvas, rect, context);
      return;
    }
    final placed = context.fit.placeRegion(sprite.source, rect);
    canvas.drawImageRect(
      sprite.page,
      placed.source,
      placed.destination,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(0, 0, 0, context.opacity),
    );
  }

  void _ask(AssetPaintContext context, {required bool onCanvas}) {
    if (_holding && context.loop) _beginPass();
    if (_holding) return;
    var lease = _lease;
    if (lease != null && lease.isFailed) {
      _failed = true;
      return;
    }
    if (lease == null || lease.isReleased) {
      // A lease that went with the clip leaving the screen is continued:
      // its frame shows at once and the clip goes on from it.
      lease = _lease = _scheduler.acquire(
        _key,
        _clip,
        onCanvas: onCanvas,
        after: lease,
      );
      if (lease == null) return;
      lease.kept = _keep;
      if (_seek case final seek?) {
        _seek = null;
        lease
          ..seekTo(seek)
          ..hideQueued();
      }
    }
    _scheduler.want(
      lease,
      _playedAt(context.time),
      onCanvas: onCanvas,
      frameStep: context.frameStepFor(_clip.info.frameRate),
    );
    _position = lease.passPosition;
    // The seek's frame drawn: the cover goes now, not at the next read.
    _keepsCover();
    // What looped is over: the pass under way is what may end. A new lease or
    // a seek counts from zero again.
    final passes = lease.passesPlayed;
    if (context.loop || passes < _looped) _looped = passes;
    if (!context.loop && passes > _looped) {
      _holding = true;
      if (context.restFrame == AssetRestFrame.last) {
        lease.hold();
      } else {
        // The first frame is the still: nothing in the slot is worth holding.
        lease.release();
        _lease = null;
      }
    }
  }

  Duration _playedAt(Duration time) {
    final last = _lastTime;
    _lastTime = time;
    if (last != null) {
      final step = time - last;
      if (!step.isNegative && step <= resumeGap) _played += step;
    }
    return _played;
  }

  @override
  void dispose() {
    unawaited(_landed?.cancel());
    if (_disposed) return;
    _disposed = true;
    _cover?.dispose();
    _cover = null;
    _held?.dispose();
    _held = null;
    _lease?.release();
    _lease = null;
    // A frame kept for a return that will not come.
    _scheduler.forget(_key);
    _still.dispose();
    _onDispose?.call();
  }
}
