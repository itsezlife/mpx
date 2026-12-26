import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';
import 'package:mpx_player/src/shared/shared_player_policy.dart';

/// One of the two ends of a list that stands in time order.
enum PlaybackEnd {
  /// Where the oldest item is.
  oldest,

  /// Where the newest item is, and where new ones come.
  newest;

  /// The other one.
  PlaybackEnd get opposite => this == oldest ? newest : oldest;
}

/// How a queue was started.
enum PlaybackStart {
  /// The user pressed the item.
  pressed,

  /// The user raised the phone to the ear.
  raised,
}

/// What a queue does with items its user has listened to already.
enum PlaybackListened {
  /// It plays them as any other.
  plays,

  /// It passes them over.
  passesOver,

  /// It ends before the first of them.
  endsAt,
}

/// How much of its source a queue holds around its item.
@immutable
final class PlaybackReach {
  /// Creates a reach.
  const PlaybackReach({this.atHand = 0, this.page = 0, this.margin = 1})
    : assert(margin > 0, 'A queue looks one item ahead at least.');

  /// How many items on each side it first takes of those the source has at
  /// hand.
  final int atHand;

  /// How many items it then asks the source to fetch at a time; 0 for never,
  /// which makes the end of what was at hand the end of the list.
  final int page;

  /// A page is asked for once fewer items than this are left on a side.
  final int margin;
}

/// How a queue shuffles.
@immutable
final class PlaybackShuffle {
  /// Creates a rule.
  const PlaybackShuffle({this.reach = 10000, this.newRoundApart});

  /// How many items it draws from.
  final int reach;

  /// How many of the items heard last come last when the queue starts over in
  /// an order drawn anew; null when it goes through the same order again.
  final int? newRoundApart;
}

/// What holding "next" or "previous" does.
@immutable
final class PlaybackScanRule {
  /// Creates a rule.
  const PlaybackScanRule({
    required this.forward,
    required this.back,
    this.after = const Duration(milliseconds: 300),
    this.stepsEvery = const Duration(seconds: 2),
    this.seeksEvery = const Duration(milliseconds: 200),
  });

  /// How long a press is before it scans; a shorter one is a tap.
  final Duration after;

  /// The speeds forward, each after the other.
  final List<double> forward;

  /// How many times faster than normal it goes back, each after the other.
  final List<double> back;

  /// How long a speed lasts before the one after it; the last one stays.
  final Duration stepsEvery;

  /// How often the way back moves the position.
  final Duration seeksEvery;
}

/// The rules of the queue of one slot.
@immutable
final class PlaybackQueueRules {
  /// Creates rules; the default goes on to the newer item, repeats and
  /// shuffles nothing and takes 20 items at a time.
  const PlaybackQueueRules({
    this.reach = const PlaybackReach(page: 20, margin: 5),
    this.next = PlaybackEnd.newest,
    this.goesOn = true,
    this.wrapsWhenAsked = false,
    this.restartsPast,
    this.listened = const {},
    this.orders = const [PlaybackOrder.normal],
    this.repeats = const [PlaybackRepeat.off],
    this.shuffle = const PlaybackShuffle(),
    this.scan,
  });

  /// How much of the source it holds.
  final PlaybackReach reach;

  /// Which way the next item lies.
  final PlaybackEnd next;

  /// Whether the next item plays by itself after the one before.
  final bool goesOn;

  /// Whether the user's "next" and "previous" lead past an end of the list to
  /// the other also when nothing repeats.
  final bool wrapsWhenAsked;

  /// How far in "previous" goes back to the beginning of the item instead of
  /// to the one before; null for never.
  final Duration? restartsPast;

  /// What it does with listened items, by how it was started; it plays them
  /// when not set.
  final Map<PlaybackStart, PlaybackListened> listened;

  /// The orders a control offers, in the order it goes through them.
  final List<PlaybackOrder> orders;

  /// The repeats a control offers, in the order it goes through them.
  final List<PlaybackRepeat> repeats;

  /// How it shuffles.
  final PlaybackShuffle shuffle;

  /// What holding "next" or "previous" does; null when it does nothing.
  final PlaybackScanRule? scan;

  /// A copy with the given parts replaced. [restartsPast] and [scan] are
  /// functions, since null is a value of them.
  PlaybackQueueRules copyWith({
    PlaybackReach? reach,
    PlaybackEnd? next,
    bool? goesOn,
    bool? wrapsWhenAsked,
    ValueGetter<Duration?>? restartsPast,
    Map<PlaybackStart, PlaybackListened>? listened,
    List<PlaybackOrder>? orders,
    List<PlaybackRepeat>? repeats,
    PlaybackShuffle? shuffle,
    ValueGetter<PlaybackScanRule?>? scan,
  }) => PlaybackQueueRules(
    reach: reach ?? this.reach,
    next: next ?? this.next,
    goesOn: goesOn ?? this.goesOn,
    wrapsWhenAsked: wrapsWhenAsked ?? this.wrapsWhenAsked,
    restartsPast: restartsPast == null ? this.restartsPast : restartsPast(),
    listened: listened ?? this.listened,
    orders: orders ?? this.orders,
    repeats: repeats ?? this.repeats,
    shuffle: shuffle ?? this.shuffle,
    scan: scan == null ? this.scan : scan(),
  );
}

/// The rules of the queues of both slots, with a preset per platform. The
/// presets are plain values; replace a part with [copyWith] or write another.
@immutable
final class PlaybackQueuePolicy {
  /// Creates a policy.
  const PlaybackQueuePolicy({
    this.voice = const PlaybackQueueRules(),
    this.music = const PlaybackQueueRules(),
  });

  /// The preset of [platform].
  factory PlaybackQueuePolicy.of(SoundPlatform platform) => switch (platform) {
    SoundPlatform.android => $Android,
    SoundPlatform.ios => $IOS,
    SoundPlatform.desktop => $Desktop,
    SoundPlatform.web => $Web,
  };

  static const List<PlaybackOrder> _everyOrder = [
    PlaybackOrder.normal,
    PlaybackOrder.reversed,
    PlaybackOrder.shuffled,
  ];
  static const List<PlaybackRepeat> _allFirst = [
    PlaybackRepeat.off,
    PlaybackRepeat.all,
    PlaybackRepeat.one,
  ];
  static const List<PlaybackRepeat> _oneFirst = [
    PlaybackRepeat.off,
    PlaybackRepeat.one,
    PlaybackRepeat.all,
  ];

  /// Android's.
  static const PlaybackQueuePolicy $Android = PlaybackQueuePolicy(
    voice: PlaybackQueueRules(
      reach: PlaybackReach(atHand: 1000),
      listened: {PlaybackStart.raised: PlaybackListened.passesOver},
    ),
    music: PlaybackQueueRules(
      reach: PlaybackReach(atHand: 1000, page: 50, margin: 10),
      next: PlaybackEnd.oldest,
      wrapsWhenAsked: true,
      restartsPast: Duration(seconds: 10),
      orders: _everyOrder,
      repeats: _allFirst,
      shuffle: PlaybackShuffle(reach: 2000),
      scan: PlaybackScanRule(forward: [4, 7, 13], back: [3, 6, 12]),
    ),
  );

  static const PlaybackReach _tens = PlaybackReach(page: 10, margin: 10);

  /// The one of iOS.
  static const PlaybackQueuePolicy $IOS = PlaybackQueuePolicy(
    voice: PlaybackQueueRules(reach: _tens),
    music: PlaybackQueueRules(
      reach: _tens,
      next: PlaybackEnd.oldest,
      restartsPast: Duration(seconds: 5),
      orders: _everyOrder,
      repeats: _oneFirst,
      shuffle: PlaybackShuffle(newRoundApart: 0),
      scan: PlaybackScanRule(
        forward: [4, 8, 16],
        back: [8, 16, 32],
        seeksEvery: Duration(milliseconds: 100),
      ),
    ),
  );

  static const PlaybackReach _window = PlaybackReach(page: 32, margin: 4);

  /// The one of macOS, Windows and Linux.
  static const PlaybackQueuePolicy $Desktop = PlaybackQueuePolicy(
    voice: PlaybackQueueRules(reach: _window),
    music: PlaybackQueueRules(
      reach: _window,
      orders: _everyOrder,
      repeats: _oneFirst,
      shuffle: PlaybackShuffle(newRoundApart: 16),
    ),
  );

  static const PlaybackReach _shown = PlaybackReach(
    atHand: 1000,
    page: 10,
    margin: 5,
  );

  /// A browser's.
  static const PlaybackQueuePolicy $Web = PlaybackQueuePolicy(
    voice: PlaybackQueueRules(
      reach: _shown,
      restartsPast: Duration(seconds: 5),
    ),
    music: PlaybackQueueRules(
      reach: _shown,
      restartsPast: Duration(seconds: 5),
      repeats: _allFirst,
      shuffle: PlaybackShuffle(newRoundApart: 16),
    ),
  );

  /// The rules of voices and round videos.
  final PlaybackQueueRules voice;

  /// The rules of music.
  final PlaybackQueueRules music;

  /// The rules of [slot].
  PlaybackQueueRules of(PlaybackSlotKind slot) => switch (slot) {
    PlaybackSlotKind.voice => voice,
    PlaybackSlotKind.music => music,
  };

  /// A copy with the given parts replaced.
  PlaybackQueuePolicy copyWith({
    PlaybackQueueRules? voice,
    PlaybackQueueRules? music,
  }) => PlaybackQueuePolicy(
    voice: voice ?? this.voice,
    music: music ?? this.music,
  );
}
