import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/record/record_at_longest.dart';
import 'package:mpx_capture/src/record/record_preview_policy.dart';
import 'package:mpx_capture/src/round/round_record_policy.dart';
import 'package:mpx_core/mpx_core.dart';

/// The platform's rules of a record session, as one replaceable value.
///
/// How the microphone opens is the recorder's (`VoiceRecordPolicy`), and what
/// a gesture means is the control's ([RecordGesturePolicy]).
@immutable
final class RecordSessionPolicy {
  /// Creates a policy.
  const RecordSessionPolicy({
    required this.shortest,
    required this.round,
    this.longest,
    this.atLongest = RecordAtLongest.preview,
    this.trim,
    this.preview = RecordPreviewPolicy.desktop,
    this.keepsTakes = false,
    this.leavingHeld = RecordLeave.asksToDiscard,
    this.leavingLocked = RecordLeave.asksToDiscard,
    this.leavingStill = RecordLeave.asksToDiscard,
    this.endsInBackground = false,
    this.startsAfterPrompt = true,
    this.startSoundWhenRaised = false,
    this.skin = const RecordSkinPolicy(),
    this.speech = RecordSpeechPolicy.off,
  });

  /// The preset of [platform].
  factory RecordSessionPolicy.of(SoundPlatform platform) => switch (platform) {
    SoundPlatform.android => android,
    SoundPlatform.ios => ios,
    SoundPlatform.desktop => desktop,
    SoundPlatform.web => web,
  };

  /// Android: a recording is never lost, but going back from a locked one asks.
  static const RecordSessionPolicy android = RecordSessionPolicy(
    shortest: Duration(milliseconds: 700),
    round: RoundRecordPolicy.android,
    trim: RecordTrimRules.android,
    preview: RecordPreviewPolicy.android,
    keepsTakes: true,
    leavingHeld: RecordLeave.mayLeave,
    leavingStill: RecordLeave.mayLeave,
    endsInBackground: true,
    startsAfterPrompt: false,
    skin: RecordSkinPolicies.android,
    speech: RecordSpeechPolicy.android,
  );

  /// iOS: a recording is never lost, and leaving one that runs asks to pause.
  static const RecordSessionPolicy ios = RecordSessionPolicy(
    shortest: Duration(milliseconds: 500),
    round: RoundRecordPolicy.ios,
    trim: RecordTrimRules.ios,
    preview: RecordPreviewPolicy.ios,
    keepsTakes: true,
    leavingHeld: RecordLeave.asksToPause,
    leavingLocked: RecordLeave.asksToPause,
    leavingStill: RecordLeave.mayLeave,
    endsInBackground: true,
    startSoundWhenRaised: true,
    skin: RecordSkinPolicies.ios,
    speech: RecordSpeechPolicy.ios,
  );

  /// The desktop: nothing is kept, so leaving asks.
  static const RecordSessionPolicy desktop = RecordSessionPolicy(
    shortest: Duration(seconds: 1),
    round: RoundRecordPolicy.desktop,
    trim: RecordTrimRules.desktop,
    longest: Duration(minutes: 100),
    atLongest: RecordAtLongest.sendHeld,
    skin: RecordSkinPolicies.desktop,
    speech: RecordSpeechPolicy.desktop,
  );

  /// The web: nothing is kept, so leaving asks.
  static const RecordSessionPolicy web = RecordSessionPolicy(
    shortest: Duration(milliseconds: 500),
    round: RoundRecordPolicy.web,
    skin: RecordSkinPolicies.web,
    speech: RecordSpeechPolicy.web,
  );

  /// A voice shorter than this is dropped where it ends.
  final Duration shortest;

  /// The limits and the encoding of a round video.
  final RoundRecordPolicy round;

  /// How long a voice may be; null for any length.
  final Duration? longest;

  /// What happens at [longest].
  final RecordAtLongest atLongest;

  /// How a voice may be cut in its preview; null when it may not.
  final RecordTrimRules? trim;

  /// How the take of a preview is heard.
  final RecordPreviewPolicy preview;

  /// Whether the take of a preview is kept in the host's store under its owner
  /// key, there for its return. Without it a recording whose owner leaves is
  /// thrown away.
  final bool keepsTakes;

  /// What leaving a held recording answers while the user can be asked.
  final RecordLeave leavingHeld;

  /// The same of a locked one.
  final RecordLeave leavingLocked;

  /// The same of a paused one and of a preview.
  final RecordLeave leavingStill;

  /// Whether a recording ends into its preview when the app is out of sight.
  final bool endsInBackground;

  /// Whether the recording goes on after the user allowed the microphone, if
  /// it is still wanted; otherwise they start it again.
  final bool startsAfterPrompt;

  /// Whether a recording started by raising the phone waits for a start sound.
  final bool startSoundWhenRaised;

  /// The answers for a skin.
  final RecordSkinPolicy skin;

  /// Which uses of speech recognition there are, where the host has any.
  final RecordSpeechPolicy speech;

  /// A copy with the given values replaced. [longest] and [trim] are functions,
  /// since null is a value of them.
  RecordSessionPolicy copyWith({
    Duration? shortest,
    RoundRecordPolicy? round,
    ValueGetter<Duration?>? longest,
    RecordAtLongest? atLongest,
    ValueGetter<RecordTrimRules?>? trim,
    RecordPreviewPolicy? preview,
    bool? keepsTakes,
    RecordLeave? leavingHeld,
    RecordLeave? leavingLocked,
    RecordLeave? leavingStill,
    bool? endsInBackground,
    bool? startsAfterPrompt,
    bool? startSoundWhenRaised,
    RecordSkinPolicy? skin,
    RecordSpeechPolicy? speech,
  }) => RecordSessionPolicy(
    shortest: shortest ?? this.shortest,
    round: round ?? this.round,
    longest: longest == null ? this.longest : longest(),
    atLongest: atLongest ?? this.atLongest,
    trim: trim == null ? this.trim : trim(),
    preview: preview ?? this.preview,
    keepsTakes: keepsTakes ?? this.keepsTakes,
    leavingHeld: leavingHeld ?? this.leavingHeld,
    leavingLocked: leavingLocked ?? this.leavingLocked,
    leavingStill: leavingStill ?? this.leavingStill,
    endsInBackground: endsInBackground ?? this.endsInBackground,
    startsAfterPrompt: startsAfterPrompt ?? this.startsAfterPrompt,
    startSoundWhenRaised: startSoundWhenRaised ?? this.startSoundWhenRaised,
    skin: skin ?? this.skin,
    speech: speech ?? this.speech,
  );
}
