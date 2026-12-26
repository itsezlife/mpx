import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// The volume the user set in the app.
@immutable
final class PlaybackVolume {
  /// Creates a volume at [level].
  const PlaybackVolume(this.level, {this.isMuted = false});

  /// The level, kept while [isMuted]: 0 to 1, and up to
  /// [PlaybackVolumeRule.loudestOf] for a kind that may be louder.
  final double level;

  /// Whether nothing is heard.
  final bool isMuted;

  @override
  bool operator ==(Object other) =>
      other is PlaybackVolume &&
      other.level == level &&
      other.isMuted == isMuted;

  @override
  int get hashCode => Object.hash(level, isMuted);

  @override
  String toString() => 'PlaybackVolume($level${isMuted ? ', muted' : ''})';
}

/// What the app's own volume is, where it has one.
@immutable
final class PlaybackVolumeRule {
  /// Creates a rule; the default is an app that leaves the volume to the
  /// system.
  const PlaybackVolumeRule({
    this.isOwn = false,
    this.initial = 1,
    this.isCubic = false,
    this.loudest = const {},
  });

  /// Whether the app shows a volume control of its own.
  final bool isOwn;

  /// The level before the user chose one.
  final double initial;

  /// Whether the gain is the cube of the level, which the ear takes for even
  /// steps.
  final bool isCubic;

  /// The highest level of a kind; 1 for one left out. An engine that cannot
  /// go over 1 plays at 1.
  final Map<SoundKind, double> loudest;

  /// The highest level of [kind].
  double loudestOf(SoundKind kind) => loudest[kind] ?? 1;

  /// The gain of [level]. Above 1 it is the level itself.
  double gainOf(double level) =>
      isCubic && level < 1 ? math.pow(level, 3).toDouble() : level;

  @override
  bool operator ==(Object other) =>
      other is PlaybackVolumeRule &&
      other.isOwn == isOwn &&
      other.initial == initial &&
      other.isCubic == isCubic &&
      mapEquals(other.loudest, loudest);

  @override
  int get hashCode => Object.hash(isOwn, initial, isCubic, loudest.length);
}

/// How long the sound of one kind takes to come and to go.
@immutable
final class PlaybackFade {
  /// Creates the fades of a kind; each is none when left out.
  const PlaybackFade({
    this.start = Duration.zero,
    this.resume = Duration.zero,
    this.pause = Duration.zero,
    this.stop = Duration.zero,
  });

  /// No fades.
  static const PlaybackFade none = PlaybackFade();

  /// In, as an item starts.
  final Duration start;

  /// In, as its user plays a paused one.
  final Duration resume;

  /// Out, as its user pauses it.
  final Duration pause;

  /// Out, as it leaves the slot while it sounds.
  final Duration stop;

  @override
  bool operator ==(Object other) =>
      other is PlaybackFade &&
      other.start == start &&
      other.resume == resume &&
      other.pause == pause &&
      other.stop == stop;

  @override
  int get hashCode => Object.hash(start, resume, pause, stop);
}

/// When playback fades. A verdict of the arbiter brings its own fade, or none.
@immutable
final class PlaybackFades {
  /// Creates the fades of [kinds]; a kind left out has none.
  const PlaybackFades({
    this.kinds = const {},
    this.pauseNeeds = Duration.zero,
    this.pauseNeedsForeground = false,
  });

  /// The fades of each kind.
  final Map<SoundKind, PlaybackFade> kinds;

  /// With less than this left a pause does not fade.
  final Duration pauseNeeds;

  /// Whether a pause fades only while the app is in the foreground.
  final bool pauseNeedsForeground;

  /// The fades of [kind].
  PlaybackFade of(SoundKind kind) => kinds[kind] ?? PlaybackFade.none;

  @override
  bool operator ==(Object other) =>
      other is PlaybackFades &&
      mapEquals(other.kinds, kinds) &&
      other.pauseNeeds == pauseNeeds &&
      other.pauseNeedsForeground == pauseNeedsForeground;

  @override
  int get hashCode =>
      Object.hash(kinds.length, pauseNeeds, pauseNeedsForeground);
}

/// What the user is shown when something plays while the volume is at zero. The
/// host reads the volume and shows it.
@immutable
final class PlaybackSilenceNotice {
  /// Nothing.
  const PlaybackSilenceNotice.none()
    : form = null,
      every = Duration.zero,
      lasts = Duration.zero;

  /// The system's volume panel, not again within [every].
  const PlaybackSilenceNotice.systemPanel({required this.every})
    : form = PlaybackSilenceForm.systemPanel,
      lasts = Duration.zero;

  /// A notice of the app's, for [lasts] or until the volume rises.
  const PlaybackSilenceNotice.notice({required this.lasts})
    : form = PlaybackSilenceForm.notice,
      every = Duration.zero;

  /// What is shown; null for nothing.
  final PlaybackSilenceForm? form;

  /// The least time between two.
  final Duration every;

  /// How long it stands.
  final Duration lasts;

  @override
  bool operator ==(Object other) =>
      other is PlaybackSilenceNotice &&
      other.form == form &&
      other.every == every &&
      other.lasts == lasts;

  @override
  int get hashCode => Object.hash(form, every, lasts);
}

/// The form of a [PlaybackSilenceNotice].
enum PlaybackSilenceForm {
  /// The system's own volume panel.
  systemPanel,

  /// A notice inside the app.
  notice,
}

/// Something playable on the screen, as a [PlaybackVolumeKeyRule] sees it.
@immutable
final class PlaybackSighting<T> {
  /// Describes [value], of which [share] (0 to 1) is on the screen.
  const PlaybackSighting(
    this.value, {
    required this.share,
    required this.isListened,
  });

  /// What the host calls it.
  final T value;

  /// How much of it is on the screen, 0 to 1.
  final double share;

  /// Whether it was played before.
  final bool isListened;
}

/// Which visible item a press on a volume key starts with sound.
@immutable
final class PlaybackVolumeKeyRule {
  /// Creates a rule.
  const PlaybackVolumeKeyRule({
    this.over = 0,
    this.unlistenedFirst = false,
    this.onlyAtRest = false,
    this.wholeFirst = false,
    this.onlyWithEmptySlots = false,
  });

  /// Android's: whatever is visible, one shown whole first, while no voice,
  /// round or music is in a slot of the player.
  static const PlaybackVolumeKeyRule $Android = PlaybackVolumeKeyRule(
    wholeFirst: true,
    onlyWithEmptySlots: true,
  );

  /// iOS's: one shown by more than 70 %, an unlistened one first, while
  /// nothing sounds.
  static const PlaybackVolumeKeyRule $IOS = PlaybackVolumeKeyRule(
    over: 0.7,
    unlistenedFirst: true,
    onlyAtRest: true,
  );

  /// An item has to show more than this share of itself.
  final double over;

  /// Whether an unlistened item comes before a listened one.
  final bool unlistenedFirst;

  /// Whether the press does nothing while the app or another one sounds.
  final bool onlyAtRest;

  /// Whether one shown whole comes before those cut off. With none shown whole
  /// it is the last of them, as the first has been scrolled past.
  final bool wholeFirst;

  /// Whether the press does nothing while a slot of the player has an item,
  /// one that is paused included.
  final bool onlyWithEmptySlots;

  /// Which of [visible], in the order of the screen, starts; null for none.
  /// [isAtRest] is whether nothing sounds now: no holder at the
  /// [SoundArbiter] and no other app; [slotsAreEmpty] whether neither slot of
  /// the player has an item.
  T? pick<T extends Object>(
    Iterable<PlaybackSighting<T>> visible, {
    required bool isAtRest,
    bool slotsAreEmpty = true,
  }) {
    if (onlyAtRest && !isAtRest) return null;
    if (onlyWithEmptySlots && !slotsAreEmpty) return null;
    final shown = [
      for (final sighting in visible)
        if (sighting.share > over) sighting,
    ];
    if (shown.isEmpty) return null;
    final fresh = shown.where((sighting) => !sighting.isListened);
    final among = unlistenedFirst && fresh.isNotEmpty ? fresh : shown;
    return (wholeFirst
            ? among.firstWhere(
                (sighting) => sighting.share >= 1,
                orElse: () => among.last,
              )
            : among.first)
        .value;
  }

  @override
  bool operator ==(Object other) =>
      other is PlaybackVolumeKeyRule &&
      other.over == over &&
      other.unlistenedFirst == unlistenedFirst &&
      other.onlyAtRest == onlyAtRest &&
      other.wholeFirst == wholeFirst &&
      other.onlyWithEmptySlots == onlyWithEmptySlots;

  @override
  int get hashCode => Object.hash(
    over,
    unlistenedFirst,
    onlyAtRest,
    wholeFirst,
    onlyWithEmptySlots,
  );
}
