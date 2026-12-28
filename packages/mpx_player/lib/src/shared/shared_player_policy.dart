import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/shared/playback_level.dart';
import 'package:mpx_player/src/shared/playback_memory_policy.dart';
import 'package:mpx_player/src/shared/playback_volume.dart';

/// The two slots of a shared player.
enum PlaybackSlotKind {
  /// Recorded voices and round videos.
  voice,

  /// Music and other audio files.
  music;

  /// The slot an item of [kind] plays in.
  static PlaybackSlotKind of(SoundKind kind) =>
      kind == SoundKind.music ? music : voice;
}

/// What a slot does once its owner (the screen an item was played from) is
/// left.
enum PlaybackLeaving {
  /// It plays on.
  goesOn,

  /// It pauses and keeps its item.
  pauses,

  /// Its item leaves the slot.
  stops,
}

/// What a slot does after the last item of its queue.
enum PlaybackQueueEnd {
  /// The item leaves the slot.
  leaves,

  /// The item stays, paused at its beginning.
  staysAtStart,
}

/// When a slot fetches the item after its own, so that it plays without a
/// wait.
enum PlaybackFetchAhead {
  /// It does not.
  never,

  /// As its own comes to sound.
  atOnce,

  /// Once its own is here whole.
  onceWhole,
}

/// Every choice of a shared player that differs from platform to platform or
/// from app to app. What one sound does to another is not among them: that is
/// the arbiter's (`SoundArbitrationPolicy`).
///
/// The presets are plain values; replace a part with [copyWith] or write
/// another.
@immutable
final class SharedPlayerPolicy {
  /// Creates a policy; the default has no fades, plays everything as a stream
  /// and goes on wherever its user is.
  const SharedPlayerPolicy({
    this.needsWhole = const {},
    this.pitchWhenFaster = 1,
    this.volume = const PlaybackVolumeRule(),
    this.fades = const PlaybackFades(),
    this.silence = const PlaybackSilenceNotice.none(),
    this.volumeKey,
    this.whenOwnerLeaves = const {},
    this.inBackground = _all,
    this.atQueueEnd = const {},
    this.fetchesNext = const {},
    this.stopsWithItsDownload = false,
    this.stopsWhenLocked = const {},
    this.speeds = const PlaybackSpeeds(),
    this.positions = const {},
    this.reports = const PlaybackReportRule(),
    this.level,
  });

  /// The preset of [platform].
  factory SharedPlayerPolicy.of(SoundPlatform platform) => switch (platform) {
    SoundPlatform.android => $Android,
    SoundPlatform.ios => $IOS,
    SoundPlatform.desktop => $Desktop,
    SoundPlatform.web => $Web,
  };

  static const Set<SoundKind> _all = {
    SoundKind.voiceMessage,
    SoundKind.roundMessage,
    SoundKind.music,
  };

  static const Map<SoundKind, PlaybackFetchAhead> _nextAtOnce = {
    SoundKind.voiceMessage: PlaybackFetchAhead.atOnce,
    SoundKind.roundMessage: PlaybackFetchAhead.atOnce,
    SoundKind.music: PlaybackFetchAhead.atOnce,
  };
  static const Map<SoundKind, PlaybackFetchAhead> _nextOnceWhole = {
    SoundKind.voiceMessage: PlaybackFetchAhead.onceWhole,
    SoundKind.roundMessage: PlaybackFetchAhead.onceWhole,
    SoundKind.music: PlaybackFetchAhead.onceWhole,
  };

  static const List<double> _sixSpeeds = [0.5, 1, 1.2, 1.5, 1.7, 2];
  static const Duration _tenMinutes = Duration(minutes: 10);
  static const PlaybackPositionRule _onSwitch = PlaybackPositionRule(
    from: Duration(minutes: 20),
    keeping: PlaybackKeeping.whenReplaced,
  );
  static const PlaybackPositionRule _iosVoice = PlaybackPositionRule(
    from: Duration(minutes: 5),
    after: Duration(seconds: 5),
    before: Duration(seconds: 5),
    every: Duration(seconds: 2),
  );

  static const Duration _musicFade = Duration(milliseconds: 300);
  static const Duration _toggleFade = Duration(milliseconds: 250);
  static const Duration _desktopFade = Duration(milliseconds: 500);
  static const PlaybackFade _toggle = PlaybackFade(
    resume: _toggleFade,
    pause: _toggleFade,
  );
  static const PlaybackFade _desktop = PlaybackFade(
    resume: _desktopFade,
    stop: _desktopFade,
  );

  /// Android's.
  static const SharedPlayerPolicy $Android = SharedPlayerPolicy(
    needsWhole: {SoundKind.voiceMessage},
    pitchWhenFaster: 0.98,
    fades: PlaybackFades(
      kinds: {
        SoundKind.music: PlaybackFade(
          start: _musicFade,
          resume: _musicFade,
          pause: _musicFade,
          stop: _musicFade,
        ),
      },
      pauseNeeds: Duration(seconds: 1),
      pauseNeedsForeground: true,
    ),
    silence: PlaybackSilenceNotice.systemPanel(every: Duration(seconds: 5)),
    volumeKey: PlaybackVolumeKeyRule.$Android,
    level: PlaybackSpectrumRule(),
    atQueueEnd: {PlaybackSlotKind.music: PlaybackQueueEnd.staysAtStart},
    fetchesNext: _nextAtOnce,
    stopsWithItsDownload: true,
    stopsWhenLocked: {SoundKind.roundMessage},
    speeds: PlaybackSpeeds(
      offered: _sixSpeeds,
      slowest: 0.2,
      fastest: 3,
      other: 1.8,
      from: {PlaybackSlotKind.music: _tenMinutes},
    ),
    positions: {
      SoundKind.voiceMessage: PlaybackPositionRule(
        from: Duration(minutes: 5),
        under: 0.99,
      ),
      SoundKind.music: PlaybackPositionRule(from: _tenMinutes, under: 0.999),
    },
  );

  /// The one of iOS.
  static const SharedPlayerPolicy $IOS = SharedPlayerPolicy(
    needsWhole: {SoundKind.voiceMessage},
    fades: PlaybackFades(
      kinds: {SoundKind.voiceMessage: _toggle, SoundKind.music: _toggle},
    ),
    silence: PlaybackSilenceNotice.notice(lasts: Duration(seconds: 4)),
    volumeKey: PlaybackVolumeKeyRule.$IOS,
    level: PlaybackPeakRule(),
    atQueueEnd: {PlaybackSlotKind.music: PlaybackQueueEnd.staysAtStart},
    fetchesNext: _nextOnceWhole,
    speeds: PlaybackSpeeds(
      slowest: 0.2,
      from: {PlaybackSlotKind.music: _tenMinutes},
    ),
    positions: {
      SoundKind.voiceMessage: _iosVoice,
      SoundKind.roundMessage: _iosVoice,
      SoundKind.music: PlaybackPositionRule(
        from: _tenMinutes,
        after: Duration(seconds: 5),
        before: Duration(seconds: 5),
        every: Duration(seconds: 2),
      ),
    },
  );

  /// The one of macOS, Windows and Linux.
  static const SharedPlayerPolicy $Desktop = SharedPlayerPolicy(
    volume: PlaybackVolumeRule(isOwn: true, initial: 0.9, isCubic: true),
    fades: PlaybackFades(
      kinds: {
        SoundKind.voiceMessage: _desktop,
        SoundKind.roundMessage: _desktop,
        SoundKind.music: _desktop,
      },
    ),
    speeds: PlaybackSpeeds(
      offered: _sixSpeeds,
      snaps: [0.8, 1, 1.2, 1.5, 1.7, 2, 2.2],
      other: 1.7,
      from: {PlaybackSlotKind.music: Duration(minutes: 20)},
    ),
    positions: {
      SoundKind.voiceMessage: _onSwitch,
      SoundKind.roundMessage: _onSwitch,
      SoundKind.music: _onSwitch,
    },
  );

  /// A browser's.
  static const SharedPlayerPolicy $Web = SharedPlayerPolicy(
    needsWhole: {SoundKind.voiceMessage},
    volume: PlaybackVolumeRule(
      isOwn: true,
      loudest: {SoundKind.voiceMessage: 2, SoundKind.roundMessage: 2},
    ),
    speeds: PlaybackSpeeds(fastest: 2),
  );

  /// The kinds that play only once their file is here whole. An item may ask
  /// for it by itself (`PlaybackItem.needsWhole`).
  final Set<SoundKind> needsWhole;

  /// What the pitch is multiplied by above normal speed, where the platform's
  /// player can.
  final double pitchWhenFaster;

  /// The app's own volume.
  final PlaybackVolumeRule volume;

  /// When the sound fades.
  final PlaybackFades fades;

  /// What is shown when something plays at zero volume.
  final PlaybackSilenceNotice silence;

  /// What a volume key starts; null where it only changes the volume.
  final PlaybackVolumeKeyRule? volumeKey;

  /// What a kind does once its owner is left; see [whenOwnerLeavesOf].
  final Map<SoundKind, PlaybackLeaving> whenOwnerLeaves;

  /// The kinds that go on while the app is in the background.
  final Set<SoundKind> inBackground;

  /// What a slot does after its queue; see [atQueueEndOf].
  final Map<PlaybackSlotKind, PlaybackQueueEnd> atQueueEnd;

  /// When the item after one of a kind is fetched; see [fetchesNextOf].
  final Map<SoundKind, PlaybackFetchAhead> fetchesNext;

  /// Whether cancelling the download of the item a slot plays ends it, also
  /// when it plays as a stream.
  final bool stopsWithItsDownload;

  /// The kinds that end once the app is locked.
  final Set<SoundKind> stopsWhenLocked;

  /// The speeds.
  final PlaybackSpeeds speeds;

  /// Which places of a kind are kept; none of a kind that is not set.
  final Map<SoundKind, PlaybackPositionRule> positions;

  /// When what was heard is reported.
  final PlaybackReportRule reports;

  /// How the level of what plays is read (`PlaybackSlot.level`); null where
  /// none is told.
  final PlaybackLevelRule? level;

  /// What [kind] does once its owner is left; it goes on when not set.
  PlaybackLeaving whenOwnerLeavesOf(SoundKind kind) =>
      whenOwnerLeaves[kind] ?? PlaybackLeaving.goesOn;

  /// What [slot] does after its queue; its item leaves when not set.
  PlaybackQueueEnd atQueueEndOf(PlaybackSlotKind slot) =>
      atQueueEnd[slot] ?? PlaybackQueueEnd.leaves;

  /// When the item after one of [kind] is fetched; never when not set.
  PlaybackFetchAhead fetchesNextOf(SoundKind kind) =>
      fetchesNext[kind] ?? PlaybackFetchAhead.never;

  /// A copy with the given parts replaced. [volumeKey] and [level] are
  /// functions, since null is a value of them.
  SharedPlayerPolicy copyWith({
    Set<SoundKind>? needsWhole,
    double? pitchWhenFaster,
    PlaybackVolumeRule? volume,
    PlaybackFades? fades,
    PlaybackSilenceNotice? silence,
    ValueGetter<PlaybackVolumeKeyRule?>? volumeKey,
    Map<SoundKind, PlaybackLeaving>? whenOwnerLeaves,
    Set<SoundKind>? inBackground,
    Map<PlaybackSlotKind, PlaybackQueueEnd>? atQueueEnd,
    Map<SoundKind, PlaybackFetchAhead>? fetchesNext,
    bool? stopsWithItsDownload,
    Set<SoundKind>? stopsWhenLocked,
    PlaybackSpeeds? speeds,
    Map<SoundKind, PlaybackPositionRule>? positions,
    PlaybackReportRule? reports,
    ValueGetter<PlaybackLevelRule?>? level,
  }) => SharedPlayerPolicy(
    needsWhole: needsWhole ?? this.needsWhole,
    pitchWhenFaster: pitchWhenFaster ?? this.pitchWhenFaster,
    volume: volume ?? this.volume,
    fades: fades ?? this.fades,
    silence: silence ?? this.silence,
    volumeKey: volumeKey == null ? this.volumeKey : volumeKey(),
    whenOwnerLeaves: whenOwnerLeaves ?? this.whenOwnerLeaves,
    inBackground: inBackground ?? this.inBackground,
    atQueueEnd: atQueueEnd ?? this.atQueueEnd,
    fetchesNext: fetchesNext ?? this.fetchesNext,
    stopsWithItsDownload: stopsWithItsDownload ?? this.stopsWithItsDownload,
    stopsWhenLocked: stopsWhenLocked ?? this.stopsWhenLocked,
    speeds: speeds ?? this.speeds,
    positions: positions ?? this.positions,
    reports: reports ?? this.reports,
    level: level == null ? this.level : level(),
  );
}
