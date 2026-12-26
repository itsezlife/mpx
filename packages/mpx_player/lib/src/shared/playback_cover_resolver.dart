import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/shared/playback_item.dart';

/// The seam, optional, through which a host finds a cover for an item that
/// brings none, as from an outside service.
///
/// An item does not carry its title, so the host looks that up by the key, and
/// decides what may be asked for at all: a service is told what is played.
///
/// Fake and contract suite: `FakePlaybackCoverResolver`,
/// `PlaybackCoverResolverContract` in `testing.dart`.
abstract interface class PlaybackCoverResolver {
  /// The picture for [item], or null when there is none or the search failed:
  /// this never throws.
  Future<MediaKey?> coverOf(PlaybackItem item);
}
