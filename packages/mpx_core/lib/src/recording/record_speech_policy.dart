import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/sound/sound_policies.dart';

/// Which uses of speech recognition a platform has, as one replaceable value.
/// None is there without the host's `RecordSpeech`.
@immutable
final class RecordSpeechPolicy {
  /// Creates a policy; without arguments everything is off.
  const RecordSpeechPolicy({
    this.transcribesVoice = false,
    this.slides = false,
    this.holdsInsteadOfVoice = false,
    this.lastWordsWithin = const Duration(seconds: 3),
  });

  /// The preset of [platform].
  factory RecordSpeechPolicy.of(SoundPlatform platform) => switch (platform) {
    SoundPlatform.android => android,
    SoundPlatform.ios || SoundPlatform.desktop || SoundPlatform.web => off,
  };

  /// Android: all of them.
  static const RecordSpeechPolicy android = RecordSpeechPolicy(
    transcribesVoice: true,
    slides: true,
    holdsInsteadOfVoice: true,
  );

  /// Every other platform.
  static const RecordSpeechPolicy off = RecordSpeechPolicy();

  /// Whether a locked voice recording is written down as it goes.
  final bool transcribesVoice;

  /// Whether a slide turns a held voice recording into a dictation, where
  /// voices are not written down already.
  final bool slides;

  /// Whether the button dictates where a voice may not be recorded.
  final bool holdsInsteadOfVoice;

  /// How long the end of a dictation waits for the recogniser's last words.
  final Duration lastWordsWithin;

  /// A copy with the given values replaced.
  RecordSpeechPolicy copyWith({
    bool? transcribesVoice,
    bool? slides,
    bool? holdsInsteadOfVoice,
    Duration? lastWordsWithin,
  }) => RecordSpeechPolicy(
    transcribesVoice: transcribesVoice ?? this.transcribesVoice,
    slides: slides ?? this.slides,
    holdsInsteadOfVoice: holdsInsteadOfVoice ?? this.holdsInsteadOfVoice,
    lastWordsWithin: lastWordsWithin ?? this.lastWordsWithin,
  );

  @override
  bool operator ==(Object other) =>
      other is RecordSpeechPolicy &&
      other.transcribesVoice == transcribesVoice &&
      other.slides == slides &&
      other.holdsInsteadOfVoice == holdsInsteadOfVoice &&
      other.lastWordsWithin == lastWordsWithin;

  @override
  int get hashCode => Object.hash(
    transcribesVoice,
    slides,
    holdsInsteadOfVoice,
    lastWordsWithin,
  );
}
