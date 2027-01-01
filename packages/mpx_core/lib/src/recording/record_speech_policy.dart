import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/sound/sound_policies.dart';

/// Which uses of speech recognition a platform has and how they end, as one
/// replaceable value. None is there without the host's `RecordSpeech`.
///
/// | | Android | iOS | desktop | web |
/// | --- | --- | --- | --- | --- |
/// | a locked voice is written down | yes | yes | yes | yes |
/// | a slide turns a held voice into a dictation | no | no | no | no |
/// | the button dictates where no voice may be recorded | yes | yes | yes | yes |
/// | that dictation stands by itself at once | no | yes | no | no |
/// | a text may go into the owner's field | yes | yes | no | yes |
/// | a dictation ends after silence | no | no | no | 30 s |
/// | how much of one sound is written down | 10 min | all | 10 min | all |
@immutable
final class RecordSpeechPolicy {
  /// Creates a policy; without arguments everything is off.
  const RecordSpeechPolicy({
    this.transcribesVoice = false,
    this.slides = false,
    this.holdsInsteadOfVoice = false,
    this.locksDictation = false,
    this.keepsText = true,
    this.silenceEnds,
    this.keptBeforeLock = const Duration(minutes: 10),
    this.longestWritten,
    this.stalledAfter = const Duration(seconds: 10),
  });

  /// The preset of [platform].
  factory RecordSpeechPolicy.of(SoundPlatform platform) => switch (platform) {
    SoundPlatform.android => android,
    SoundPlatform.ios => ios,
    SoundPlatform.desktop => desktop,
    SoundPlatform.web => web,
  };

  /// Android: a dictation lasts as long as it is held, or locked.
  static const RecordSpeechPolicy android = RecordSpeechPolicy(
    transcribesVoice: true,
    holdsInsteadOfVoice: true,
    longestWritten: Duration(minutes: 10),
  );

  /// iOS: a dictation stands by itself from its start.
  static const RecordSpeechPolicy ios = RecordSpeechPolicy(
    transcribesVoice: true,
    holdsInsteadOfVoice: true,
    locksDictation: true,
  );

  /// The desktop: what was said is sent or thrown away, never put into the
  /// field.
  static const RecordSpeechPolicy desktop = RecordSpeechPolicy(
    transcribesVoice: true,
    holdsInsteadOfVoice: true,
    keepsText: false,
    longestWritten: Duration(minutes: 10),
  );

  /// The web: a dictation nobody speaks into ends.
  static const RecordSpeechPolicy web = RecordSpeechPolicy(
    transcribesVoice: true,
    holdsInsteadOfVoice: true,
    silenceEnds: Duration(seconds: 30),
  );

  /// No use at all.
  static const RecordSpeechPolicy off = RecordSpeechPolicy();

  /// Whether a locked voice recording is written down as it goes.
  final bool transcribesVoice;

  /// Whether a slide turns a held voice recording into a dictation, where
  /// voices are not written down already.
  final bool slides;

  /// Whether the button dictates where a voice may not be recorded.
  final bool holdsInsteadOfVoice;

  /// Whether a dictation is locked from its start, so that letting the button
  /// go changes nothing.
  final bool locksDictation;

  /// Whether a text may go into the owner's field. Without it a dictation that
  /// is not sent is thrown away, when it is let go as when its owner leaves.
  final bool keepsText;

  /// How long a dictation goes on without a new word before it ends into the
  /// field; null for ever. Waiting for a model does not count.
  final Duration? silenceEnds;

  /// How much sound of a recording is kept for its text before the lock. What
  /// comes after that is not written down.
  final Duration keptBeforeLock;

  /// How much of one sound is written down; null for all of it. The recording
  /// goes on without its text. A recording that goes on from its take begins
  /// another sound.
  final Duration? longestWritten;

  /// How long the recogniser may be silent once the sound is over before it
  /// counts as broken down, so that one that hangs does not hold the text for
  /// ever. It counts only while it listens, from its latest sign of life: a
  /// model that downloads or loads is waited for.
  final Duration stalledAfter;

  /// A copy with the given values replaced. [silenceEnds] and [longestWritten]
  /// are functions, since null is a value of them.
  RecordSpeechPolicy copyWith({
    bool? transcribesVoice,
    bool? slides,
    bool? holdsInsteadOfVoice,
    bool? locksDictation,
    bool? keepsText,
    ValueGetter<Duration?>? silenceEnds,
    Duration? keptBeforeLock,
    ValueGetter<Duration?>? longestWritten,
    Duration? stalledAfter,
  }) => RecordSpeechPolicy(
    transcribesVoice: transcribesVoice ?? this.transcribesVoice,
    slides: slides ?? this.slides,
    holdsInsteadOfVoice: holdsInsteadOfVoice ?? this.holdsInsteadOfVoice,
    locksDictation: locksDictation ?? this.locksDictation,
    keepsText: keepsText ?? this.keepsText,
    silenceEnds: silenceEnds == null ? this.silenceEnds : silenceEnds(),
    keptBeforeLock: keptBeforeLock ?? this.keptBeforeLock,
    longestWritten: longestWritten == null
        ? this.longestWritten
        : longestWritten(),
    stalledAfter: stalledAfter ?? this.stalledAfter,
  );

  @override
  bool operator ==(Object other) =>
      other is RecordSpeechPolicy &&
      other.transcribesVoice == transcribesVoice &&
      other.slides == slides &&
      other.holdsInsteadOfVoice == holdsInsteadOfVoice &&
      other.locksDictation == locksDictation &&
      other.keepsText == keepsText &&
      other.silenceEnds == silenceEnds &&
      other.keptBeforeLock == keptBeforeLock &&
      other.longestWritten == longestWritten &&
      other.stalledAfter == stalledAfter;

  @override
  int get hashCode => Object.hash(
    transcribesVoice,
    slides,
    holdsInsteadOfVoice,
    locksDictation,
    keepsText,
    silenceEnds,
    keptBeforeLock,
    longestWritten,
    stalledAfter,
  );
}
