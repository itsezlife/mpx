import 'package:meta/meta.dart';
import 'package:mpx_core/src/sound/sound_arbitration_policy.dart';
import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/sound_holding_policy.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';
import 'package:mpx_core/src/sound/sound_output.dart';

/// What the app's one audio session on iOS is for.
enum AppleSoundCategory {
  /// Mixes with other apps and obeys the silent switch.
  ambient,

  /// Silences other apps and obeys the silent switch.
  soloAmbient,

  /// Sounds whatever the silent switch says.
  playback,

  /// Sounds and records. The only one that can be heard in the earpiece.
  playAndRecord,
}

/// How the system treats the session's sound within its category.
enum AppleSoundMode {
  /// Nothing special.
  standard,

  /// Pauses, rather than gets quieter, for another app's spoken prompt.
  spokenAudio,

  /// The sound of a video.
  moviePlayback,

  /// The microphone of a video being recorded.
  videoRecording,

  /// A call.
  voiceChat,

  /// A video call.
  videoChat,

  /// As little processing as there is.
  measurement,
}

/// What the session allows besides its category.
enum AppleSoundOption {
  /// Other apps go on.
  mixWithOthers,

  /// Other apps go on, quieter.
  duckOthers,

  /// Other apps go on, those that speak pause.
  interruptSpokenAudio,

  /// Hands-free devices, which have a microphone.
  allowBluetoothHandsFree,

  /// Bluetooth devices made for music, while the category records.
  allowBluetoothMusic,

  /// AirPlay, while the category records.
  allowAirPlay,

  /// The loudspeaker instead of the earpiece, also beside a headset.
  defaultToSpeaker,
}

/// One setup of the audio session on iOS.
///
/// [of] is the default for each decision of the arbiter. A host changes it by
/// giving `AppleSoundHands` another function, usually one that calls [of] and
/// then [copyWith].
@immutable
final class AppleSoundSetup {
  /// Creates a setup.
  const AppleSoundSetup(
    this.category, {
    this.mode = AppleSoundMode.standard,
    this.options = const {},
    this.prefersSpeaker = false,
    this.input = const SoundInput.system(),
  });

  /// The setup [decision] asks for, or null when what is set stays: only
  /// [SoundResting.unchanged] says so.
  ///
  /// The earpiece is reached by a category that records, not by an override
  /// of the output; the loudspeaker of a recording is an override.
  static AppleSoundSetup? of(SoundDecision decision) => switch (decision) {
    SoundDecision$Rest(resting: SoundResting.ambient) => const AppleSoundSetup(
      AppleSoundCategory.ambient,
    ),
    SoundDecision$Rest(resting: SoundResting.soloAmbient) =>
      const AppleSoundSetup(AppleSoundCategory.soloAmbient),
    SoundDecision$Rest(resting: SoundResting.unchanged) => null,
    final SoundDecision$Hold hold => AppleSoundSetup._hold(hold),
  };

  factory AppleSoundSetup._hold(SoundDecision$Hold hold) {
    final isCall = hold.kinds.contains(SoundKind.call);
    final records = hold.input != null;
    final playsAtEar = !records && hold.output is SoundOutput$Earpiece;
    return AppleSoundSetup(
      records || playsAtEar
          ? AppleSoundCategory.playAndRecord
          : AppleSoundCategory.playback,
      mode: isCall ? AppleSoundMode.voiceChat : AppleSoundMode.standard,
      options: {
        if (records) AppleSoundOption.allowBluetoothHandsFree,
        if (isCall || playsAtEar) AppleSoundOption.allowBluetoothMusic,
        if (isCall || hold.stance == SoundStance.mix)
          AppleSoundOption.mixWithOthers
        else if (hold.stance == SoundStance.duckOthers)
          AppleSoundOption.duckOthers,
      },
      prefersSpeaker:
          records && hold.output is SoundOutput$SpeakerUnlessHeadset,
      input: switch ((hold.input, hold.output)) {
        // The system takes a device's output along with its microphone.
        (SoundInput$System(), SoundOutput$Device(:final id)) =>
          SoundInput.device(id),
        (final input?, _) => input,
        (null, _) => const SoundInput.system(),
      },
    );
  }

  /// The category.
  final AppleSoundCategory category;

  /// The mode.
  final AppleSoundMode mode;

  /// The options.
  final Set<AppleSoundOption> options;

  /// Whether the loudspeaker is heard rather than the earpiece while no
  /// headset is connected. For [AppleSoundCategory.playAndRecord]; the other
  /// categories do so anyway.
  final bool prefersSpeaker;

  /// The microphone.
  final SoundInput input;

  /// A copy with the given values replaced.
  AppleSoundSetup copyWith({
    AppleSoundCategory? category,
    AppleSoundMode? mode,
    Set<AppleSoundOption>? options,
    bool? prefersSpeaker,
    SoundInput? input,
  }) => AppleSoundSetup(
    category ?? this.category,
    mode: mode ?? this.mode,
    options: options ?? this.options,
    prefersSpeaker: prefersSpeaker ?? this.prefersSpeaker,
    input: input ?? this.input,
  );

  @override
  bool operator ==(Object other) =>
      other is AppleSoundSetup &&
      other.category == category &&
      other.mode == mode &&
      other.options.length == options.length &&
      other.options.containsAll(options) &&
      other.prefersSpeaker == prefersSpeaker &&
      other.input == input;

  @override
  int get hashCode => Object.hash(
    category,
    mode,
    Object.hashAllUnordered(options),
    prefersSpeaker,
    input,
  );

  @override
  String toString() =>
      'AppleSoundSetup(${category.name}, ${mode.name}, '
      '${[for (final option in options) option.name]}, '
      'speaker: $prefersSpeaker, input: $input)';
}
