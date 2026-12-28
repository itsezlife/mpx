import 'dart:ui' show Rect, Size;

import 'package:meta/meta.dart';
import 'package:mpx_core/src/asset/asset_fit.dart';

/// The frame a playback that does not loop rests on once its pass is over.
///
/// Existing behaviours differ: two go back to the first frame, one stays on the
/// last (unverified). It is a per-attach value so a host can
/// follow either.
enum AssetRestFrame {
  /// The pass ends back on the first frame.
  first,

  /// The pass ends on the last frame.
  last,
}

/// How one surface behaves with an asset it attached: whether it plays, loops,
/// shows the first frame early and rounds its corners.
///
/// A profile is per attach. It never splits a cache entry (that is the
/// `AssetSpec`'s job), so one decoded asset serves a looping surface and a
/// still one at once.
@immutable
final class AssetProfile {
  /// Creates a profile; the default is a still surface.
  const AssetProfile({
    this.animate = false,
    this.loop = true,
    this.restFrame = AssetRestFrame.first,
    this.autoplayFirstFrame = true,
    this.cornerRadius = 0,
    this.fit = AssetFit.contain,
    this.halfFrameRate = false,
    this.foreground = false,
    this.advanceFloor = 0,
    this.rasterPreview = true,
  }) : assert(cornerRadius >= 0, 'A corner radius cannot be negative.'),
       assert(
         advanceFloor >= 0 && advanceFloor <= 1,
         'The advance floor is a fraction, 0 to 1.',
       );

  /// Whether the surface wants the asset to play when it is visible and no
  /// pause layer is set.
  ///
  /// A surface that does not animate never moves the asset: its binding
  /// paints at the playback time of its first paint, however the shared clock
  /// moves for the others, and says it does not animate
  /// (`AssetPaintContext.animate`). Alone on its entry it shows one frame.
  /// Sharing the entry with a playing surface, it shows the frame that
  /// surface is at whenever it repaints, because a decoded frame sequence is
  /// one playback per entry; a surface that must hold the first frame asks
  /// for `AssetVariant.firstFrame`, which is an entry of its own.
  final bool animate;

  /// Whether a playing asset starts again after its last frame.
  ///
  /// When false the binding plays one pass, holds the [restFrame] and says it
  /// ended (`AssetBinding.playback`); `AssetBinding.replay` plays another.
  ///
  /// It joins an entry that already plays, a loop of another surface's too: it
  /// shows the frame that is on, and once it is the one painting it plays that
  /// pass to its end and holds. So a surface that takes content over from a
  /// loop (a cell handed back to where it came from) attaches with this false
  /// before the loop detaches: nothing jumps, and it rests within one pass.
  final bool loop;

  /// The frame a pass that does not [loop] rests on. Read only when [loop] is
  /// false; a loop never rests.
  final AssetRestFrame restFrame;

  /// Whether the surface shows the first frame as soon as it exists, before
  /// the full asset is ready or while it is not playing. When false the
  /// binding keeps its placeholder until the full stage.
  final bool autoplayFirstFrame;

  /// Logical corner radius the binding clips what it paints to; 0 for none.
  /// It rounds the picture as [fit] places it: a picture shown whole
  /// ([AssetFit.contain]) in a box of another proportion is rounded at its
  /// own corners, not the box's ([roundedArea]).
  final double cornerRadius;

  /// The rectangle [cornerRadius] rounds in [box]: the picture of [picture]
  /// pixels as a contain fit places it, else (a cover fit, or a picture of
  /// unknown size) the box.
  Rect roundedArea(Rect box, Size? picture) {
    if (fit != AssetFit.contain || picture == null || picture.isEmpty) {
      return box;
    }
    return fit.place(picture, box).destination;
  }

  /// How the content fills the rectangle it is painted in: whole ([AssetFit.contain],
  /// the default) or filling it and cut at the edge ([AssetFit.cover]). Applies
  /// to the content and to its thumbnail alike, so the two never differ in
  /// crop when one replaces the other.
  final AssetFit fit;

  /// Whether a playing asset shows only every second frame of a source
  /// authored above [halfFrameRateAbove] fps: 30 fps for a 60 fps animation.
  ///
  /// For a surface that draws assets small (a cell of a content grid), where
  /// 60 fps is not visibly smoother and each frame costs a render and a post
  /// per asset: a grid of 25 playing animations posts 1500 frames a second at
  /// full rate. Animations drawn at up to 90 dp are limited the same way (every
  /// second frame). Unlike the fps cap of the
  /// playback policy, which only spaces a binding's repaints, this changes
  /// the frames asked for, so a surface that repaints every frame for other
  /// reasons still renders half of them. A source at 30 fps or below plays
  /// every frame. An entry shared by a surface at half rate and one at full
  /// rate shows the frames of whichever painted last.
  final bool halfFrameRate;

  /// Whether the surface stands over the others, as a content preview does
  /// over the grid it was opened from.
  ///
  /// Two things follow, both for a preview:
  ///
  /// - Each attach plays its own pass from the first frame
  ///   (`AssetPaintable.rewind` when the binding starts to play: the preview
  ///   opens at frame 0). Without it a
  ///   preview opened again on content it showed before would go on from the
  ///   frame its entry stopped at, which the entry's cache keeps: the still
  ///   first, then a jump to that frame once the frame lands.
  /// - A background hold of the scope (`AssetCacheScope.holdBackground`)
  ///   does not hold it: the others keep their frames while it plays, as
  ///   every image below the preview's layer stops its animation.
  ///
  /// The decoded asset is one playback for every binding of its entry, so a
  /// foreground surface that shares its entry with another restarts that one
  /// too; a preview is drawn at a size of its own, and so has its own entry.
  final bool foreground;

  /// The smallest visible fraction (`AssetBinding.visibleFraction`) at which
  /// a playing binding advances; 0, the default, advances whenever any of it
  /// shows.
  ///
  /// Below it the binding stays shown but holds its frame, as a held binding
  /// does, and plays on from that frame once enough of it shows again. A
  /// scrolling list that plays every visible clip sets it so a clip mostly
  /// scrolled away costs no frames; the Android default is 0.25.
  final double advanceFloor;

  /// Whether the surface shows the content's raster preview (the picture of
  /// a few dozen pixels, blurred, that the descriptor carries or the
  /// pipeline derived) while the content loads; true, the default, shows it.
  ///
  /// False: the binding shows nothing at that stage (its readiness is
  /// `AssetStage.none` and it paints the placeholder) and keeps no such
  /// preview as its stand-in, so the thumbnail or the content rises over the
  /// surface's own placeholder rather than over a blur. For a surface whose
  /// content is drawn over a transparent ground (a sticker, a custom emoji):
  /// a blurred square under it reads as a smear, and shows through the
  /// content's transparent parts until the content is opaque. An outline
  /// preview is drawn either way. The entry still decodes the preview for
  /// the other surfaces of its content.
  final bool rasterPreview;

  /// This profile with the given fields replaced.
  AssetProfile copyWith({
    bool? animate,
    bool? loop,
    AssetRestFrame? restFrame,
    bool? autoplayFirstFrame,
    double? cornerRadius,
    AssetFit? fit,
    bool? halfFrameRate,
    bool? foreground,
    double? advanceFloor,
    bool? rasterPreview,
  }) => AssetProfile(
    animate: animate ?? this.animate,
    loop: loop ?? this.loop,
    restFrame: restFrame ?? this.restFrame,
    autoplayFirstFrame: autoplayFirstFrame ?? this.autoplayFirstFrame,
    cornerRadius: cornerRadius ?? this.cornerRadius,
    fit: fit ?? this.fit,
    halfFrameRate: halfFrameRate ?? this.halfFrameRate,
    foreground: foreground ?? this.foreground,
    advanceFloor: advanceFloor ?? this.advanceFloor,
    rasterPreview: rasterPreview ?? this.rasterPreview,
  );

  /// The source frame rate above which [halfFrameRate] skips every second
  /// frame.
  static const double halfFrameRateAbove = 30;

  @override
  bool operator ==(Object other) =>
      other is AssetProfile &&
      other.animate == animate &&
      other.loop == loop &&
      other.restFrame == restFrame &&
      other.autoplayFirstFrame == autoplayFirstFrame &&
      other.cornerRadius == cornerRadius &&
      other.fit == fit &&
      other.halfFrameRate == halfFrameRate &&
      other.foreground == foreground &&
      other.advanceFloor == advanceFloor &&
      other.rasterPreview == rasterPreview;

  @override
  int get hashCode => Object.hash(
    animate,
    loop,
    restFrame,
    autoplayFirstFrame,
    cornerRadius,
    fit,
    halfFrameRate,
    foreground,
    advanceFloor,
    rasterPreview,
  );

  @override
  String toString() =>
      'AssetProfile(animate: $animate, loop: $loop, '
      'restFrame: ${restFrame.name}, autoplayFirstFrame: $autoplayFirstFrame, cornerRadius: $cornerRadius, fit: ${fit.name}, '
      'halfFrameRate: $halfFrameRate, foreground: $foreground, '
      'advanceFloor: $advanceFloor, rasterPreview: $rasterPreview)';
}
