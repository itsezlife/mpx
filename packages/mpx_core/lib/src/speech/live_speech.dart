import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/speech/speech_download.dart';
import 'package:mpx_core/src/speech/speech_failure.dart';
import 'package:mpx_core/src/speech/spoken_language.dart';
import 'package:mpx_core/src/speech/spoken_text.dart';

/// Where the recogniser of a live sound is.
///
/// It goes from [LiveSpeechStage.kept] on, may download and load more than
/// once when the language changes, may wait for a person to ask for a model, and
/// ends with [LiveSpeechStage.done] or
/// [LiveSpeechStage.failed].
@immutable
sealed class LiveSpeechStage {
  const LiveSpeechStage();

  /// The sound is only kept: nobody asked for its text yet.
  const factory LiveSpeechStage.kept() = LiveSpeechStage$Kept;

  /// What the language needs is being fetched. The sound waits for it.
  const factory LiveSpeechStage.downloading(SpeechDownload download) =
      LiveSpeechStage$Downloading;

  /// What [language] needs is missing, and is only fetched when a person asks:
  /// with `RecordListening.pickLanguage`, or by turning to another language
  /// that is here. The sound waits for it. A recogniser may also go on by
  /// itself, when it hears a language it has or may fetch.
  const factory LiveSpeechStage.needsModel(SpokenLanguage language) =
      LiveSpeechStage$NeedsModel;

  /// It gets ready; nothing is missing. The sound waits for it.
  const factory LiveSpeechStage.loading() = LiveSpeechStage$Loading;

  /// It writes down what it hears, or what it kept.
  const factory LiveSpeechStage.listening() = LiveSpeechStage$Listening;

  /// Everything that was said is written.
  const factory LiveSpeechStage.done() = LiveSpeechStage$Done;

  /// It gave up. The text so far stays.
  const factory LiveSpeechStage.failed(SpeechFailure reason) =
      LiveSpeechStage$Failed;

  /// Whether nothing comes after it.
  bool get isOver => switch (this) {
    LiveSpeechStage$Done() || LiveSpeechStage$Failed() => true,
    LiveSpeechStage$Kept() ||
    LiveSpeechStage$NeedsModel() ||
    LiveSpeechStage$Downloading() ||
    LiveSpeechStage$Loading() ||
    LiveSpeechStage$Listening() => false,
  };
}

/// See [LiveSpeechStage.kept].
final class LiveSpeechStage$Kept extends LiveSpeechStage {
  /// Creates the stage.
  const LiveSpeechStage$Kept();

  @override
  bool operator ==(Object other) => other is LiveSpeechStage$Kept;

  @override
  int get hashCode => (LiveSpeechStage$Kept).hashCode;

  @override
  String toString() => 'LiveSpeechStage.kept()';
}

/// See [LiveSpeechStage.downloading].
final class LiveSpeechStage$Downloading extends LiveSpeechStage {
  /// Creates the stage.
  const LiveSpeechStage$Downloading(this.download);

  /// How far it is.
  final SpeechDownload download;

  @override
  bool operator ==(Object other) =>
      other is LiveSpeechStage$Downloading && other.download == download;

  @override
  int get hashCode => Object.hash(LiveSpeechStage$Downloading, download);

  @override
  String toString() => 'LiveSpeechStage.downloading($download)';
}

/// See [LiveSpeechStage.needsModel].
final class LiveSpeechStage$NeedsModel extends LiveSpeechStage {
  /// Creates the stage.
  const LiveSpeechStage$NeedsModel(this.language);

  /// The language whose model it is, to ask for.
  final SpokenLanguage language;

  @override
  bool operator ==(Object other) =>
      other is LiveSpeechStage$NeedsModel && other.language == language;

  @override
  int get hashCode => Object.hash(LiveSpeechStage$NeedsModel, language);

  @override
  String toString() => 'LiveSpeechStage.needsModel($language)';
}

/// See [LiveSpeechStage.loading].
final class LiveSpeechStage$Loading extends LiveSpeechStage {
  /// Creates the stage.
  const LiveSpeechStage$Loading();

  @override
  bool operator ==(Object other) => other is LiveSpeechStage$Loading;

  @override
  int get hashCode => (LiveSpeechStage$Loading).hashCode;

  @override
  String toString() => 'LiveSpeechStage.loading()';
}

/// See [LiveSpeechStage.listening].
final class LiveSpeechStage$Listening extends LiveSpeechStage {
  /// Creates the stage.
  const LiveSpeechStage$Listening();

  @override
  bool operator ==(Object other) => other is LiveSpeechStage$Listening;

  @override
  int get hashCode => (LiveSpeechStage$Listening).hashCode;

  @override
  String toString() => 'LiveSpeechStage.listening()';
}

/// See [LiveSpeechStage.done].
final class LiveSpeechStage$Done extends LiveSpeechStage {
  /// Creates the stage.
  const LiveSpeechStage$Done();

  @override
  bool operator ==(Object other) => other is LiveSpeechStage$Done;

  @override
  int get hashCode => (LiveSpeechStage$Done).hashCode;

  @override
  String toString() => 'LiveSpeechStage.done()';
}

/// See [LiveSpeechStage.failed].
final class LiveSpeechStage$Failed extends LiveSpeechStage {
  /// Creates the stage.
  const LiveSpeechStage$Failed(this.reason);

  /// Why.
  final SpeechFailure reason;

  @override
  bool operator ==(Object other) =>
      other is LiveSpeechStage$Failed && other.reason == reason;

  @override
  int get hashCode => Object.hash(LiveSpeechStage$Failed, reason);

  @override
  String toString() => 'LiveSpeechStage.failed($reason)';
}

/// What a live sound has been written down as so far, and what its recogniser
/// does.
@immutable
final class LiveSpeech {
  /// Creates a state.
  const LiveSpeech({
    this.text = const SpokenText(),
    this.stage = const LiveSpeechStage.kept(),
    this.language,
    this.isLanguagePicked = false,
    this.languages = const [],
  });

  /// The whole text so far. Once the [stage] is over every word is committed.
  final SpokenText text;

  /// What the recogniser does.
  final LiveSpeechStage stage;

  /// The language that was heard or picked; null while it is not sure. What is
  /// written until then is in the likeliest one.
  final SpokenLanguage? language;

  /// Whether [language] was picked by hand, so that none is detected.
  final bool isLanguagePicked;

  /// The languages a person can pick from now, likeliest first. Empty where
  /// there is nothing to pick.
  final List<SpokenLanguage> languages;

  /// A copy with the given values replaced. [language] is a function, since
  /// null is a value of it.
  LiveSpeech copyWith({
    SpokenText? text,
    LiveSpeechStage? stage,
    ValueGetter<SpokenLanguage?>? language,
    bool? isLanguagePicked,
    List<SpokenLanguage>? languages,
  }) => LiveSpeech(
    text: text ?? this.text,
    stage: stage ?? this.stage,
    language: language == null ? this.language : language(),
    isLanguagePicked: isLanguagePicked ?? this.isLanguagePicked,
    languages: languages ?? this.languages,
  );

  @override
  bool operator ==(Object other) =>
      other is LiveSpeech &&
      other.text == text &&
      other.stage == stage &&
      other.language == language &&
      other.isLanguagePicked == isLanguagePicked &&
      listEquals(other.languages, languages);

  @override
  int get hashCode => Object.hash(
    text,
    stage,
    language,
    isLanguagePicked,
    Object.hashAll(languages),
  );

  @override
  String toString() => 'LiveSpeech($text, $stage, $language)';
}
