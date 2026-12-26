import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_listened_sink.dart';

/// A [PlaybackListenedSink] that remembers what it was told.
final class FakePlaybackListenedSink implements PlaybackListenedSink {
  /// Creates a sink that counts an item as listened to at [counts].
  FakePlaybackListenedSink({this.counts = PlaybackMoment.playing});

  /// The moment that counts.
  final PlaybackMoment counts;

  /// Everything told, oldest first.
  final List<(PlaybackItem, PlaybackMoment)> told = [];

  /// The items listened to, in the order they first were.
  final List<PlaybackItem> listened = [];

  @override
  void reached(PlaybackItem item, PlaybackMoment moment) {
    told.add((item, moment));
    final isTime = moment.index >= counts.index;
    if (isTime && !listened.contains(item)) listened.add(item);
  }
}
