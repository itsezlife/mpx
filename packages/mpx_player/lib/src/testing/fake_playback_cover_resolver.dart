import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/shared/playback_cover_resolver.dart';
import 'package:mpx_player/src/shared/playback_item.dart';

/// A [PlaybackCoverResolver] over a map.
final class FakePlaybackCoverResolver implements PlaybackCoverResolver {
  /// Creates a resolver that knows [covers].
  FakePlaybackCoverResolver([Map<PlaybackItemKey, MediaKey>? covers])
    : covers = {...?covers};

  /// The covers it knows.
  final Map<PlaybackItemKey, MediaKey> covers;

  /// Every item asked for, oldest first.
  final List<PlaybackItem> asked = [];

  @override
  Future<MediaKey?> coverOf(PlaybackItem item) async {
    asked.add(item);
    return covers[item.key];
  }
}
