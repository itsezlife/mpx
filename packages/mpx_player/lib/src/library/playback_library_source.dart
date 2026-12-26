import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/now_playing/now_playing_details.dart';
import 'package:mpx_player/src/shared/playback_queue_policy.dart';
import 'package:mpx_player/src/shared/playback_queue_source.dart';

/// A folder of a [PlaybackLibrarySource]: of items, or of more folders.
@immutable
final class PlaybackFolder {
  /// Creates a folder of the items of [source]; without one it holds folders.
  const PlaybackFolder({
    required this.id,
    required this.title,
    this.subtitle,
    this.cover,
    this.source,
    this.first = PlaybackEnd.newest,
  });

  /// Its name, unique among the folders beside it.
  final String id;

  /// What it is called, in its user's language.
  final String title;

  /// The line under the title.
  final String? subtitle;

  /// Its picture.
  final NowPlayingCover? cover;

  /// Its items, which are also the queue an item of it plays from. Null when it
  /// holds folders.
  final PlaybackQueueSource? source;

  /// The end of [source] its items are listed from.
  final PlaybackEnd first;

  @override
  String toString() => 'PlaybackFolder($id, $title)';
}

/// The seam a host fills to have its items found outside the app, as on a car's
/// screen: folders, and in each a `PlaybackQueueSource`.
///
/// It is asked only while someone looks. It notifies when what it has is another
/// or may not be shown now, and answers a locked app, for one, with no folders.
///
/// Fake and contract suite: `FakePlaybackLibrarySource`,
/// `PlaybackLibrarySourceContract` in `testing.dart`.
abstract interface class PlaybackLibrarySource implements Listenable {
  /// The folders in the folder at [path], the ids from the top down; those at
  /// the top for an empty one. None for a folder that is not there, or that
  /// holds items. A source that could not ask completes with an error.
  Future<List<PlaybackFolder>> folders(List<String> path);
}
