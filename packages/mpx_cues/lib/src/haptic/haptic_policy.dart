import 'package:meta/meta.dart';
import 'package:mpx_core/mpx_core.dart';

/// When haptics are played on a platform: a plain value a host may replace.
@immutable
final class HapticPolicy {
  /// Creates a policy. As it stands nothing silences a haptic.
  const HapticPolicy({this.isStillWhileRecording = false});

  /// Whether there is no haptic while the microphone records.
  final bool isStillWhileRecording;
}

/// The presets: one [HapticPolicy] per platform.
abstract final class HapticPolicies {
  /// The preset of [platform].
  static HapticPolicy of(SoundPlatform platform) => switch (platform) {
    SoundPlatform.android => android,
    SoundPlatform.ios => ios,
    SoundPlatform.desktop => desktop,
    SoundPlatform.web => web,
  };

  /// Android's.
  static const HapticPolicy android = HapticPolicy();

  /// iOS's: a recording would hear the phone tremble. The system says the same
  /// of a session that records, so a host that takes the rule away also needs
  /// a session that allows haptics.
  static const HapticPolicy ios = HapticPolicy(isStillWhileRecording: true);

  /// The desktop's.
  static const HapticPolicy desktop = HapticPolicy();

  /// The web's.
  static const HapticPolicy web = HapticPolicy();
}
