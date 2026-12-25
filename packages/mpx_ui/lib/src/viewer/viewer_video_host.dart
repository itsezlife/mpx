import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/viewer/gallery_source.dart';

/// The host holds a video still for a moment: a hand is on its timeline, the
/// user looks for a frame of it, or a picture of it is being made.
///
/// The viewer leaves its play button as it was before, and whatever plays or
/// pauses the video by hand (the button, a click on the picture, a key) does
/// nothing until the host lets go.
@immutable
final class ViewerVideoHold {
  /// Creates the hold.
  const ViewerVideoHold({
    required this.isPlaying,
    this.hidesPlay = false,
    this.isBusy = false,
  });

  /// Whether the video plays on after it: the play button is as over one that
  /// plays, though the player stands still.
  final bool isPlaying;

  /// Whether the picture is free of the play button meanwhile.
  final bool hidesPlay;

  /// Whether the host makes a picture of the video meanwhile: a spinner turns
  /// in the play button's place.
  final bool isBusy;

  @override
  bool operator ==(Object other) =>
      other is ViewerVideoHold &&
      other.isPlaying == isPlaying &&
      other.hidesPlay == hidesPlay &&
      other.isBusy == isBusy;

  @override
  int get hashCode => Object.hash(isPlaying, hidesPlay, isBusy);
}

/// A host's hand on the videos a `MediaViewer` plays: an editor, whose
/// controls lie over the page and whose surface shares the item's player.
///
/// Every answer is about the item now; [changes] tells when one is another.
abstract interface class ViewerVideoHost {
  /// Tells that an answer changed. Not during a build.
  Listenable get changes;

  /// Whether [item]'s player is made with an effect chain from the start, so
  /// that changing its colours later does not start it anew.
  bool usesEffects(GalleryItem item);

  /// Whether the host says how [item] loops and what comes at its end. The
  /// viewer's own rule is away meanwhile, and holds again afterwards.
  bool leads(GalleryItem item);

  /// Whether the host shows [item]'s timeline: the viewer's seek bar is away.
  bool hasTimeline(GalleryItem item);

  /// How the host holds [item] still now; null while it does not.
  ViewerVideoHold? holdOf(GalleryItem item);

  /// What is shown in the box of [item]'s picture in place of what its player
  /// shows; null for the player's own.
  Widget? buildPicture(BuildContext context, GalleryItem item);

  /// Asked before the system's back or Escape closes the viewer. True when the
  /// host took it, for something it had open.
  bool back();
}
