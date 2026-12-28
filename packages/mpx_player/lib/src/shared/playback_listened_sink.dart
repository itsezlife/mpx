import 'package:mpx_player/src/shared/playback_item.dart';

/// A moment of an item's play at which it may count as listened to.
enum PlaybackMoment {
  /// It was asked for: a slot has it, and its file may still have to come.
  asked,

  /// It first sounded.
  playing,

  /// Its position first moved on.
  progressed,
}

/// The seam through which a host learns that an item was played: to mark it
/// as listened to, here and for others.
///
/// Fake and contract suite: `FakePlaybackListenedSink`,
/// `PlaybackListenedSinkContract` in `testing.dart`.
abstract interface class PlaybackListenedSink {
  /// [item] reached [moment]. A play tells each moment once, in their order;
  /// going on after a pause, a repeat or a new try after a failure is the same
  /// play. An item played again later tells them again.
  ///
  /// The sink picks the moment that counts. A later one than that counts too,
  /// when that one was not told.
  void reached(PlaybackItem item, PlaybackMoment moment);
}
