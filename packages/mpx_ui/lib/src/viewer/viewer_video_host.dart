import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/viewer/gallery_source.dart';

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

  /// Whether [item]'s picture is free of the play button now, while the user
  /// looks for a frame of it.
  bool hidesPlay(GalleryItem item);

  /// Whether [item] only stands still for the moment, held by the host, and
  /// plays on after it: the play button is as over a video that plays.
  bool isHeldPlaying(GalleryItem item);

  /// What is shown in the box of [item]'s picture in place of what its player
  /// shows; null for the player's own.
  Widget? buildPicture(BuildContext context, GalleryItem item);

  /// Asked before the system's back or Escape closes the viewer. True when the
  /// host took it, for something it had open.
  bool back();
}
