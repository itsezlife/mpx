import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/clip/clip_hearing_policy.dart';
import 'package:mpx_speech/src/engine/speech_engine_policy.dart';
import 'package:mpx_speech/src/live/live_speech_policy.dart';
import 'package:mpx_speech/src/models/speech_fetch_policy.dart';

/// Every rule of speech on the device in one value, with a preset for each
/// platform.
@immutable
final class DeviceSpeechPolicy {
  /// Creates a policy.
  const DeviceSpeechPolicy({
    required this.engine,
    required this.live,
    required this.clips,
    required this.fetches,
  });

  /// The presets of [platform].
  factory DeviceSpeechPolicy.of(SoundPlatform platform) => DeviceSpeechPolicy(
    engine: SpeechEnginePolicy.of(platform),
    live: LiveSpeechPolicy.of(platform),
    clips: ClipHearingPolicy.of(platform),
    fetches: SpeechFetchPolicy.of(platform),
  );

  /// What the engine may take of the device.
  final SpeechEnginePolicy engine;

  /// How live speech is written down, and how its language is told. The
  /// language of a recording is told by the same rules.
  final LiveSpeechPolicy live;

  /// How a recording is heard.
  final ClipHearingPolicy clips;

  /// What is fetched without being asked for.
  final SpeechFetchPolicy fetches;

  /// A copy with the given values replaced.
  DeviceSpeechPolicy copyWith({
    SpeechEnginePolicy? engine,
    LiveSpeechPolicy? live,
    ClipHearingPolicy? clips,
    SpeechFetchPolicy? fetches,
  }) => DeviceSpeechPolicy(
    engine: engine ?? this.engine,
    live: live ?? this.live,
    clips: clips ?? this.clips,
    fetches: fetches ?? this.fetches,
  );
}
