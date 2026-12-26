import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/now_playing/now_playing_command.dart';

/// What of a shared player the system's controls show and offer, and what stays
/// awake for it.
///
/// The presets are plain values; replace a part with [copyWith], or write
/// another.
@immutable
final class NowPlayingPolicy {
  /// Creates a policy; the default shows nothing.
  const NowPlayingPolicy({
    this.controls = const {},
    this.stepsNeedNeighbour = false,
    this.skipBy = const Duration(seconds: 15),
    this.speeds = const [1, 1.5, 2],
    this.hidesWhenLocked = false,
    this.keepsAppAwake = const {},
    this.keepsScreenOn = const {},
  });

  /// The preset of [platform], or of a browser when [isWeb].
  factory NowPlayingPolicy.of(TargetPlatform platform, {bool isWeb = kIsWeb}) =>
      switch (platform) {
        _ when isWeb => $Web,
        TargetPlatform.android => $Android,
        TargetPlatform.iOS => $IOS,
        TargetPlatform.macOS => $MacOS,
        TargetPlatform.windows => $Windows,
        TargetPlatform.linux => $Linux,
        TargetPlatform.fuchsia => const NowPlayingPolicy(),
      };

  static const Set<SoundKind> _all = {
    SoundKind.voiceMessage,
    SoundKind.roundMessage,
    SoundKind.music,
  };

  static const Set<NowPlayingControl> _androidVoice = {
    NowPlayingControl.playPause,
    NowPlayingControl.stop,
    NowPlayingControl.seek,
    NowPlayingControl.open,
  };

  /// Android's: a voice has no next and no previous.
  static const NowPlayingPolicy $Android = NowPlayingPolicy(
    controls: {
      SoundKind.voiceMessage: _androidVoice,
      SoundKind.roundMessage: _androidVoice,
      SoundKind.music: {
        ..._androidVoice,
        NowPlayingControl.previous,
        NowPlayingControl.next,
        NowPlayingControl.repeat,
      },
    },
    keepsAppAwake: _all,
    keepsScreenOn: {SoundKind.roundMessage},
  );

  /// The one of iOS: music only. What plays is kept alive by the app's sound.
  static const NowPlayingPolicy $IOS = NowPlayingPolicy(
    controls: {
      SoundKind.music: {
        NowPlayingControl.playPause,
        NowPlayingControl.previous,
        NowPlayingControl.next,
        NowPlayingControl.seek,
      },
    },
  );

  static const Set<NowPlayingControl> _steps = {
    NowPlayingControl.playPause,
    NowPlayingControl.stop,
    NowPlayingControl.previous,
    NowPlayingControl.next,
  };

  static const Set<NowPlayingControl> _transport = {
    ..._steps,
    NowPlayingControl.seek,
    NowPlayingControl.skip,
  };

  /// The one of macOS.
  static const NowPlayingPolicy $MacOS = NowPlayingPolicy(
    controls: {
      SoundKind.voiceMessage: _transport,
      SoundKind.roundMessage: _transport,
      SoundKind.music: _transport,
    },
    stepsNeedNeighbour: true,
    hidesWhenLocked: true,
    keepsAppAwake: _all,
    keepsScreenOn: {SoundKind.roundMessage},
  );

  static const Set<NowPlayingControl> _windows = {
    ..._steps,
    NowPlayingControl.open,
  };

  /// The one of Windows: no seek.
  static const NowPlayingPolicy $Windows = NowPlayingPolicy(
    controls: {
      SoundKind.voiceMessage: _windows,
      SoundKind.roundMessage: _windows,
      SoundKind.music: _windows,
    },
    stepsNeedNeighbour: true,
    hidesWhenLocked: true,
    keepsAppAwake: _all,
    keepsScreenOn: {SoundKind.roundMessage},
  );

  static const Set<NowPlayingControl> _linux = {
    ..._steps,
    NowPlayingControl.seek,
    NowPlayingControl.skip,
    NowPlayingControl.volume,
    NowPlayingControl.open,
  };

  /// The one of Linux: the app's volume too.
  static const NowPlayingPolicy $Linux = NowPlayingPolicy(
    controls: {
      SoundKind.voiceMessage: _linux,
      SoundKind.roundMessage: _linux,
      SoundKind.music: {..._linux, NowPlayingControl.repeat},
    },
    stepsNeedNeighbour: true,
    hidesWhenLocked: true,
    keepsAppAwake: _all,
    keepsScreenOn: {SoundKind.roundMessage},
  );

  /// A browser's.
  static const NowPlayingPolicy $Web = NowPlayingPolicy(
    controls: {
      SoundKind.voiceMessage: _transport,
      SoundKind.roundMessage: _transport,
      SoundKind.music: _transport,
    },
    skipBy: Duration(seconds: 10),
  );

  /// The kinds that are shown, and what each offers. A kind that is not here is
  /// not shown.
  final Map<SoundKind, Set<NowPlayingControl>> controls;

  /// Whether next and previous are offered only while the queue has an item
  /// there.
  final bool stepsNeedNeighbour;

  /// How far a skip goes where the system does not say.
  final Duration skipBy;

  /// The speeds to choose from, for kinds that offer
  /// [NowPlayingControl.speed].
  final List<double> speeds;

  /// Whether nothing is shown while the app is locked.
  final bool hidesWhenLocked;

  /// The kinds that keep the app awake while they play.
  final Set<SoundKind> keepsAppAwake;

  /// The kinds that keep the screen on while they play.
  final Set<SoundKind> keepsScreenOn;

  /// A copy with the given parts replaced.
  NowPlayingPolicy copyWith({
    Map<SoundKind, Set<NowPlayingControl>>? controls,
    bool? stepsNeedNeighbour,
    Duration? skipBy,
    List<double>? speeds,
    bool? hidesWhenLocked,
    Set<SoundKind>? keepsAppAwake,
    Set<SoundKind>? keepsScreenOn,
  }) => NowPlayingPolicy(
    controls: controls ?? this.controls,
    stepsNeedNeighbour: stepsNeedNeighbour ?? this.stepsNeedNeighbour,
    skipBy: skipBy ?? this.skipBy,
    speeds: speeds ?? this.speeds,
    hidesWhenLocked: hidesWhenLocked ?? this.hidesWhenLocked,
    keepsAppAwake: keepsAppAwake ?? this.keepsAppAwake,
    keepsScreenOn: keepsScreenOn ?? this.keepsScreenOn,
  );
}
