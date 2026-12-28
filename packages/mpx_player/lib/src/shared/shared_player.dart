import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/player/player_state.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_level.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';
import 'package:mpx_player/src/shared/playback_slot_state.dart';
import 'package:mpx_player/src/shared/playback_volume.dart';
import 'package:mpx_player/src/shared/shared_player_policy.dart';

/// The one player of an app's voices, round videos and music.
///
/// It has two slots on every platform, [voice] and [music], each with an item,
/// a queue, a speed, an order and what it repeats. What one does to the other is the
/// sound arbiter's to say; where platforms differ in the rest is a value of
/// [policy].
///
/// A view owns nothing here. It reads a slot, or [watch]es its item, and sends
/// commands; what plays goes on when the view is gone. No command throws: one
/// that has nothing to act on does nothing, and a start that cannot happen is
/// told by [refusal].
///
/// A host creates one per app. Fake and contract suite: `FakeSharedPlayer`,
/// `SharedPlayerContract` in `testing.dart`.
abstract interface class SharedPlayer {
  /// Its choices.
  SharedPlayerPolicy get policy;

  /// The slot of voices and round videos.
  PlaybackSlot get voice;

  /// The slot of music.
  PlaybackSlot get music;

  /// The slot a bar and the system's controls show: [voice] while it has an
  /// item, else [music], or null while both are empty.
  ValueListenable<PlaybackSlot?> get foremost;

  /// The last start that did not happen, told each time; null after one that
  /// did.
  ValueListenable<PlaybackRefusal?> get refusal;

  /// The volume the user set in the app.
  ValueListenable<PlaybackVolume> get volume;

  /// Sets [volume] to [level], heard.
  void setVolume(double level);

  /// Mutes, or goes back to the level before.
  void setMuted({required bool muted});

  /// What the slot of the item named [key] does, as long as that is its item;
  /// empty otherwise. It notifies for no other item.
  ValueListenable<PlaybackSlotState> watch(PlaybackItemKey key);

  /// Whether something here plays [item].
  bool canPlay(PlaybackItem item);

  /// Plays [item] in the slot of its kind, from [startAt] or from its
  /// beginning, and what [queue] has after it. An item the slot has goes on
  /// from where it is.
  void play(PlaybackItem item, {PlaybackQueue? queue, Duration? startAt});

  /// A volume key was pressed while [visible], in the order of the screen, can
  /// be started with sound: which of them starts by
  /// [SharedPlayerPolicy.volumeKey], or null when the key is to change the
  /// volume.
  ///
  /// The host tells of the press (`PlaybackVolumeKeys`), starts what it is
  /// given (a round by [play], a silent video with its sound) and keeps the
  /// press from the system. It leaves out of [visible] what sounds already and
  /// what may be seen only once, and tells nothing while something covers the
  /// conversation. During a call the answer is null.
  T? volumeKeyPressed<T extends Object>(Iterable<PlaybackSighting<T>> visible);

  /// The user left [owner] (`PlaybackItemKey.owner`); see
  /// [SharedPlayerPolicy.whenOwnerLeaves].
  void leaveOwner(String owner);

  /// The app was locked; see [SharedPlayerPolicy.stopsWhenLocked].
  void lock();

  /// Ends both slots.
  void dispose();
}

/// One slot of a [SharedPlayer].
abstract interface class PlaybackSlot {
  /// Which it is.
  PlaybackSlotKind get kind;

  /// What it does.
  ValueListenable<PlaybackSlotState> get state;

  /// Where its item is now, read while painting.
  Duration get position;

  /// What shows its item's picture (`PlayerPicture`); null while the item has
  /// none.
  ValueListenable<PlayerState?> get picture;

  /// How loud its item is now, by [SharedPlayerPolicy.level]; null while
  /// nothing plays, the item's kind has no level or its engine tells none
  /// (AVPlayer, a browser).
  ///
  /// The sound is read only while somebody listens here, and the value stands
  /// at null otherwise. It is of what the file holds, whatever the volume, and
  /// a little ahead of what is heard. It changes with every reading: listen
  /// from what paints, not from what builds.
  ValueListenable<PlaybackLevel?> get level;

  /// The queue its item plays from, for a list of what is next; null while it
  /// has none.
  ValueListenable<PlaybackQueue?> get queue;

  /// Plays its item on, or tries a failed one again.
  void play();

  /// Pauses its item.
  void pause();

  /// Moves its item to [position].
  void seekTo(Duration position);

  /// The user took hold of the position: with [pauses] nothing is heard until
  /// [releasePosition]. The state stays; [seekTo] moves it meanwhile.
  void holdPosition({bool pauses = false});

  /// The user let go of the position: the item goes on as before, or plays in
  /// any case when [plays].
  void releasePosition({bool plays = false});

  /// Plays this item and the coming ones at [speed], as
  /// [SharedPlayerPolicy.speeds] rounds it. An item too short to take a speed
  /// plays at 1, and the choice waits for the next that does.
  void setSpeed(double speed);

  /// The speed chosen last that is not 1: what a control that only turns
  /// "faster" on and off goes to.
  double get otherSpeed;

  /// Runs through its playing item at [rate] until it is null again. The
  /// chosen speed stays.
  void scan(double? rate);

  /// Sets what it repeats.
  void setRepeat(PlaybackRepeat repeat);

  /// Goes through this queue and the coming ones in [order].
  void setOrder(PlaybackOrder order);

  /// Goes on to the next item of its queue, or as soon as the queue has it.
  void next();

  /// Goes back to the one before.
  void previous();

  /// Ends its item and drops its queue.
  void close();
}
