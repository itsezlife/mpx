import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/speech/spoken_language.dart';

/// Why speech was not written down. None of them touches the recording.
@immutable
sealed class SpeechFailure {
  const SpeechFailure();

  /// There is no recogniser here: its library is missing, or the host has it
  /// turned off.
  const factory SpeechFailure.unavailable() = SpeechFailure$Unavailable;

  /// The model for [language] is not on the device. Either it may not be
  /// fetched without being asked for, or, with [fetchFailed], it did not
  /// arrive.
  const factory SpeechFailure.noModel({
    SpokenLanguage? language,
    bool fetchFailed,
  }) = SpeechFailure$NoModel;

  /// It could not be told which language is spoken.
  const factory SpeechFailure.languageUnknown() = SpeechFailure$LanguageUnknown;

  /// No model writes [language]; null when only that much is known.
  const factory SpeechFailure.languageNotSupported([SpokenLanguage? language]) =
      SpeechFailure$LanguageNotSupported;

  /// The sound is longer than [longest], where the recogniser says how long it
  /// may be.
  const factory SpeechFailure.tooLong([Duration? longest]) =
      SpeechFailure$TooLong;

  /// Nothing is said in the sound.
  const factory SpeechFailure.noSpeech() = SpeechFailure$NoSpeech;

  /// The sound of a file like this cannot be had here.
  const factory SpeechFailure.soundNotSupported() =
      SpeechFailure$SoundNotSupported;

  /// The file, or the service that would write it down, was not reached.
  const factory SpeechFailure.unreachable() = SpeechFailure$Unreachable;

  /// The service takes no more for now.
  const factory SpeechFailure.tooMany() = SpeechFailure$TooMany;

  /// The recogniser broke down. [cause] is for a log.
  const factory SpeechFailure.failed([Object? cause]) = SpeechFailure$Failed;
}

/// See [SpeechFailure.unavailable].
final class SpeechFailure$Unavailable extends SpeechFailure {
  /// Creates the failure.
  const SpeechFailure$Unavailable();

  @override
  bool operator ==(Object other) => other is SpeechFailure$Unavailable;

  @override
  int get hashCode => (SpeechFailure$Unavailable).hashCode;

  @override
  String toString() => 'SpeechFailure.unavailable()';
}

/// See [SpeechFailure.noModel].
final class SpeechFailure$NoModel extends SpeechFailure {
  /// Creates the failure.
  const SpeechFailure$NoModel({this.language, this.fetchFailed = false});

  /// The language whose model it is; null when none was chosen yet.
  final SpokenLanguage? language;

  /// Whether it was asked for and did not arrive.
  final bool fetchFailed;

  @override
  bool operator ==(Object other) =>
      other is SpeechFailure$NoModel &&
      other.language == language &&
      other.fetchFailed == fetchFailed;

  @override
  int get hashCode => Object.hash(SpeechFailure$NoModel, language, fetchFailed);

  @override
  String toString() =>
      'SpeechFailure.noModel($language, fetchFailed: $fetchFailed)';
}

/// See [SpeechFailure.languageUnknown].
final class SpeechFailure$LanguageUnknown extends SpeechFailure {
  /// Creates the failure.
  const SpeechFailure$LanguageUnknown();

  @override
  bool operator ==(Object other) => other is SpeechFailure$LanguageUnknown;

  @override
  int get hashCode => (SpeechFailure$LanguageUnknown).hashCode;

  @override
  String toString() => 'SpeechFailure.languageUnknown()';
}

/// See [SpeechFailure.languageNotSupported].
final class SpeechFailure$LanguageNotSupported extends SpeechFailure {
  /// Creates the failure.
  const SpeechFailure$LanguageNotSupported([this.language]);

  /// The language that was heard or asked for.
  final SpokenLanguage? language;

  @override
  bool operator ==(Object other) =>
      other is SpeechFailure$LanguageNotSupported && other.language == language;

  @override
  int get hashCode => Object.hash(SpeechFailure$LanguageNotSupported, language);

  @override
  String toString() => 'SpeechFailure.languageNotSupported($language)';
}

/// See [SpeechFailure.tooLong].
final class SpeechFailure$TooLong extends SpeechFailure {
  /// Creates the failure.
  const SpeechFailure$TooLong([this.longest]);

  /// How long a sound may be.
  final Duration? longest;

  @override
  bool operator ==(Object other) =>
      other is SpeechFailure$TooLong && other.longest == longest;

  @override
  int get hashCode => Object.hash(SpeechFailure$TooLong, longest);

  @override
  String toString() => 'SpeechFailure.tooLong($longest)';
}

/// See [SpeechFailure.noSpeech].
final class SpeechFailure$NoSpeech extends SpeechFailure {
  /// Creates the failure.
  const SpeechFailure$NoSpeech();

  @override
  bool operator ==(Object other) => other is SpeechFailure$NoSpeech;

  @override
  int get hashCode => (SpeechFailure$NoSpeech).hashCode;

  @override
  String toString() => 'SpeechFailure.noSpeech()';
}

/// See [SpeechFailure.soundNotSupported].
final class SpeechFailure$SoundNotSupported extends SpeechFailure {
  /// Creates the failure.
  const SpeechFailure$SoundNotSupported();

  @override
  bool operator ==(Object other) => other is SpeechFailure$SoundNotSupported;

  @override
  int get hashCode => (SpeechFailure$SoundNotSupported).hashCode;

  @override
  String toString() => 'SpeechFailure.soundNotSupported()';
}

/// See [SpeechFailure.unreachable].
final class SpeechFailure$Unreachable extends SpeechFailure {
  /// Creates the failure.
  const SpeechFailure$Unreachable();

  @override
  bool operator ==(Object other) => other is SpeechFailure$Unreachable;

  @override
  int get hashCode => (SpeechFailure$Unreachable).hashCode;

  @override
  String toString() => 'SpeechFailure.unreachable()';
}

/// See [SpeechFailure.tooMany].
final class SpeechFailure$TooMany extends SpeechFailure {
  /// Creates the failure.
  const SpeechFailure$TooMany();

  @override
  bool operator ==(Object other) => other is SpeechFailure$TooMany;

  @override
  int get hashCode => (SpeechFailure$TooMany).hashCode;

  @override
  String toString() => 'SpeechFailure.tooMany()';
}

/// See [SpeechFailure.failed].
final class SpeechFailure$Failed extends SpeechFailure {
  /// Creates the failure.
  const SpeechFailure$Failed([this.cause]);

  /// The underlying error, for logs; not part of what makes two equal.
  final Object? cause;

  @override
  bool operator ==(Object other) => other is SpeechFailure$Failed;

  @override
  int get hashCode => (SpeechFailure$Failed).hashCode;

  @override
  String toString() => 'SpeechFailure.failed()';
}
