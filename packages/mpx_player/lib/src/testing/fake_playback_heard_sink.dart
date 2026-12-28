import 'package:mpx_player/src/shared/playback_heard.dart';

/// A [PlaybackHeardSink] that remembers what it was told.
final class FakePlaybackHeardSink implements PlaybackHeardSink {
  /// Everything reported, oldest first.
  final List<PlaybackHeard> reports = [];

  @override
  void heard(PlaybackHeard heard) => reports.add(heard);
}
