import 'package:meta/meta.dart';
import 'package:mpx_core/mpx_core.dart';

/// What the device's ringer is set to.
enum RingerMode {
  /// It rings. What a device without a ringer always says.
  normal,

  /// It vibrates.
  vibrate,

  /// It is silent.
  silent,
}

/// How samples are played on a platform: a plain value a host may replace.
///
/// What a sample does to other sounds is not here; that is the arbitration
/// table's.
@immutable
final class SamplePolicy {
  /// Creates a policy. As it stands nothing silences a sample and any number
  /// sounds at once.
  const SamplePolicy({
    this.voices,
    this.silentRingers = const {},
    this.isSilentInQuietMode = false,
  }) : assert(voices == null || voices > 0, 'a sample needs a voice');

  /// How many samples sound at once; the oldest ends for one more. Null for
  /// any number.
  final int? voices;

  /// The ringer modes that silence a sample nobody asked to hear.
  final Set<RingerMode> silentRingers;

  /// Whether the device's quiet mode silences a sample nobody asked to hear.
  final bool isSilentInQuietMode;

  /// Whether a sample nobody asked to hear is silent now.
  bool silences({required RingerMode ringer, required bool isQuiet}) =>
      silentRingers.contains(ringer) || (isSilentInQuietMode && isQuiet);
}

/// The presets: one [SamplePolicy] per platform.
abstract final class SamplePolicies {
  /// The preset of [platform].
  static SamplePolicy of(SoundPlatform platform) => switch (platform) {
    SoundPlatform.android => android,
    SoundPlatform.ios => ios,
    SoundPlatform.desktop => desktop,
    SoundPlatform.web => web,
  };

  /// Android's: a few voices, so that a tone goes on beside three quick ticks;
  /// silent unless the ringer is on and nothing asks for quiet.
  static const SamplePolicy android = SamplePolicy(
    voices: 4,
    silentRingers: {RingerMode.vibrate, RingerMode.silent},
    isSilentInQuietMode: true,
  );

  /// iOS's: the system applies the silent switch by itself.
  static const SamplePolicy ios = SamplePolicy();

  /// The desktop's.
  static const SamplePolicy desktop = SamplePolicy();

  /// The web's: a new sample replaces the one that still sounds.
  static const SamplePolicy web = SamplePolicy(voices: 1);
}
