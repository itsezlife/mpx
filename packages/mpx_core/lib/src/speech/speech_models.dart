import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/speech/speech_download.dart';
import 'package:mpx_core/src/speech/spoken_language.dart';

/// The models speech is written down with on the device, without a widget:
/// what a settings surface draws and asks for.
///
/// A model is a file that serves a group of languages. A person chooses
/// languages; what is fetched and deleted are the files behind them.
///
/// ## Contract
///
/// - Nothing throws: what goes wrong is in [state], and what a state does not
///   take is ignored.
/// - [download] is the person's wish: it works on any network, fetches the
///   newest file, and goes on from where a [pause] or a failure left it.
///   Asking twice is asking once.
/// - A newer file is the model's `update`. The one that is here serves until
///   the newer one is in.
/// - [delete] takes the file, and so every language it serves, along with an
///   update under way. They are no longer chosen; the last one gone, languages
///   are detected again.
/// - Languages are detected while none is chosen.
///
/// `SpeechModelsContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class SpeechModels {
  /// What there is.
  ValueListenable<SpeechModelsState> get state;

  /// Asks for the list of models again, as when a settings surface opens. The
  /// old list stays until the new one is in.
  void refresh();

  /// Fetches the model of [language], or its update.
  void download(SpokenLanguage language);

  /// Stops fetching the model of [language]; what has arrived stays.
  void pause(SpokenLanguage language);

  /// Deletes the model of [language].
  void delete(SpokenLanguage language);

  /// Deletes every model, and what they need beside them. Fetching stops too.
  void deleteAll();

  /// Writes the language of [variant] in that variant. Nothing is fetched or
  /// chosen for it.
  void pickVariant(SpokenLanguage variant);

  /// Writes down in [languages] alone; in whichever is spoken when it is
  /// empty. One that is not offered is left out. What a tap on a language comes
  /// to is [SpeechModelsState.toggled].
  void choose(List<SpokenLanguage> languages);
}

/// Whether there are models to choose from.
enum SpeechModelsListing {
  /// The list is being looked for, and there is none yet.
  looking,

  /// It is here.
  listed,

  /// It did not arrive. What was fetched before still works.
  failed,

  /// Speech cannot be written down on this device.
  unavailable,
}

/// The models and the languages of a [SpeechModels].
@immutable
final class SpeechModelsState {
  /// Creates a state.
  const SpeechModelsState({
    this.listing = SpeechModelsListing.looking,
    this.models = const [],
    this.languages = const [],
    this.chosen = const [],
  });

  /// Whether the list is here.
  final SpeechModelsListing listing;

  /// The models. Every one serves a language of [languages].
  final List<SpeechModel> models;

  /// The languages to choose from, in the order they are offered.
  final List<SpeechModelLanguage> languages;

  /// The languages a person chose to speak; empty while languages are
  /// detected.
  final List<SpokenLanguage> chosen;

  /// Whether the language is told from the sound among all there are.
  bool get detectsLanguage => chosen.isEmpty;

  /// Whether any model is here, so that there is something to delete.
  bool get hasModels => models.any((model) => model.isReady);

  /// The entry of [language]; null when there is none.
  SpeechModelLanguage? entryOf(SpokenLanguage language) => languages
      .where((entry) => entry.language.isSameBase(language))
      .firstOrNull;

  /// The model that serves [language]; null when none does.
  SpeechModel? modelOf(SpokenLanguage language) {
    final id = entryOf(language)?.modelId;
    return models.where((model) => model.id == id).firstOrNull;
  }

  /// The other languages that come and go with [language], since one file
  /// serves them all.
  List<SpokenLanguage> sharedWith(SpokenLanguage language) {
    final entry = entryOf(language);
    return [
      for (final other in languages)
        if (entry != null &&
            other.modelId == entry.modelId &&
            other.language != entry.language)
          other.language,
    ];
  }

  /// What [chosen] becomes when a person taps [language]: alone while
  /// languages are detected, otherwise one more or one less. Without the last
  /// one languages are detected again.
  List<SpokenLanguage> toggled(SpokenLanguage language) =>
      chosen.contains(language)
      ? [
          for (final other in chosen)
            if (other != language) other,
        ]
      : [...chosen, language];

  /// A copy with the given values replaced.
  SpeechModelsState copyWith({
    SpeechModelsListing? listing,
    List<SpeechModel>? models,
    List<SpeechModelLanguage>? languages,
    List<SpokenLanguage>? chosen,
  }) => SpeechModelsState(
    listing: listing ?? this.listing,
    models: models ?? this.models,
    languages: languages ?? this.languages,
    chosen: chosen ?? this.chosen,
  );

  @override
  bool operator ==(Object other) =>
      other is SpeechModelsState &&
      other.listing == listing &&
      listEquals(other.models, models) &&
      listEquals(other.languages, languages) &&
      listEquals(other.chosen, chosen);

  @override
  int get hashCode => Object.hash(
    listing,
    Object.hashAll(models),
    Object.hashAll(languages),
    Object.hashAll(chosen),
  );

  @override
  String toString() =>
      'SpeechModelsState(${listing.name}, $models, chosen: $chosen)';
}

/// The name of a [SpeechModel], the same for each of its revisions.
extension type const SpeechModelId(String value) implements String {}

/// A language a person can choose.
@immutable
final class SpeechModelLanguage {
  /// Creates an entry.
  const SpeechModelLanguage({
    required this.language,
    required this.modelId,
    this.variants = const [],
    this.variant,
  });

  /// The language, without a variant.
  final SpokenLanguage language;

  /// The [SpeechModel.id] of the model that serves it.
  final SpeechModelId modelId;

  /// The ways it can be written; empty when there is only one.
  final List<SpokenLanguage> variants;

  /// The one of [variants] it is written in.
  final SpokenLanguage? variant;

  @override
  bool operator ==(Object other) =>
      other is SpeechModelLanguage &&
      other.language == language &&
      other.modelId == modelId &&
      listEquals(other.variants, variants) &&
      other.variant == variant;

  @override
  int get hashCode =>
      Object.hash(language, modelId, Object.hashAll(variants), variant);

  @override
  String toString() => 'SpeechModelLanguage($language, $modelId, $variant)';
}

/// A file that serves one or more languages.
@immutable
final class SpeechModel {
  /// Creates a model.
  const SpeechModel({
    required this.id,
    required this.size,
    this.status = const SpeechModelStatus.absent(),
    this.update,
  });

  /// What tells it from the others.
  final SpeechModelId id;

  /// The bytes to fetch for it, with those of what it needs beside it that is
  /// not here; its own once it is here.
  final int size;

  /// Whether it is here.
  final SpeechModelStatus status;

  /// The newer file, until it has taken this one's place; null when there is
  /// none.
  final SpeechModelUpdate? update;

  /// Whether it can be written with now.
  bool get isReady => status is SpeechModelStatus$Ready;

  /// A copy with the given values replaced. [update] is a function, since null
  /// is a value of it.
  SpeechModel copyWith({
    int? size,
    SpeechModelStatus? status,
    ValueGetter<SpeechModelUpdate?>? update,
  }) => SpeechModel(
    id: id,
    size: size ?? this.size,
    status: status ?? this.status,
    update: update == null ? this.update : update(),
  );

  @override
  bool operator ==(Object other) =>
      other is SpeechModel &&
      other.id == id &&
      other.size == size &&
      other.status == status &&
      other.update == update;

  @override
  int get hashCode => Object.hash(id, size, status, update);

  @override
  String toString() => 'SpeechModel($id, $size, $status, $update)';
}

/// A newer file of a model that is here.
@immutable
final class SpeechModelUpdate {
  /// Creates an update.
  const SpeechModelUpdate({
    required this.size,
    this.status = const SpeechModelStatus.absent(),
  });

  /// The bytes to fetch for it, with what comes along.
  final int size;

  /// How far it is. Never ready: then it is the model.
  final SpeechModelStatus status;

  @override
  bool operator ==(Object other) =>
      other is SpeechModelUpdate &&
      other.size == size &&
      other.status == status;

  @override
  int get hashCode => Object.hash(size, status);

  @override
  String toString() => 'SpeechModelUpdate($size, $status)';
}

/// Whether the file of a model is here.
@immutable
sealed class SpeechModelStatus {
  const SpeechModelStatus();

  /// It is not. [hasFailed] when it was asked for and did not arrive, or
  /// arrived broken.
  const factory SpeechModelStatus.absent({bool hasFailed}) =
      SpeechModelStatus$Absent;

  /// It is being fetched, and made ready at the end of it.
  const factory SpeechModelStatus.downloading(SpeechDownload download) =
      SpeechModelStatus$Downloading;

  /// A part of it is here, and the rest waits to be asked for.
  const factory SpeechModelStatus.paused(SpeechDownload download) =
      SpeechModelStatus$Paused;

  /// It is here.
  const factory SpeechModelStatus.ready() = SpeechModelStatus$Ready;
}

/// See [SpeechModelStatus.absent].
final class SpeechModelStatus$Absent extends SpeechModelStatus {
  /// Creates the status.
  const SpeechModelStatus$Absent({this.hasFailed = false});

  /// Whether the last try to fetch it failed.
  final bool hasFailed;

  @override
  bool operator ==(Object other) =>
      other is SpeechModelStatus$Absent && other.hasFailed == hasFailed;

  @override
  int get hashCode => Object.hash(SpeechModelStatus$Absent, hasFailed);

  @override
  String toString() => 'SpeechModelStatus.absent(hasFailed: $hasFailed)';
}

/// See [SpeechModelStatus.downloading].
final class SpeechModelStatus$Downloading extends SpeechModelStatus {
  /// Creates the status.
  const SpeechModelStatus$Downloading(this.download);

  /// How far it is.
  final SpeechDownload download;

  @override
  bool operator ==(Object other) =>
      other is SpeechModelStatus$Downloading && other.download == download;

  @override
  int get hashCode => Object.hash(SpeechModelStatus$Downloading, download);

  @override
  String toString() => 'SpeechModelStatus.downloading($download)';
}

/// See [SpeechModelStatus.paused].
final class SpeechModelStatus$Paused extends SpeechModelStatus {
  /// Creates the status.
  const SpeechModelStatus$Paused(this.download);

  /// How far it came.
  final SpeechDownload download;

  @override
  bool operator ==(Object other) =>
      other is SpeechModelStatus$Paused && other.download == download;

  @override
  int get hashCode => Object.hash(SpeechModelStatus$Paused, download);

  @override
  String toString() => 'SpeechModelStatus.paused($download)';
}

/// See [SpeechModelStatus.ready].
final class SpeechModelStatus$Ready extends SpeechModelStatus {
  /// Creates the status.
  const SpeechModelStatus$Ready();

  @override
  bool operator ==(Object other) => other is SpeechModelStatus$Ready;

  @override
  int get hashCode => (SpeechModelStatus$Ready).hashCode;

  @override
  String toString() => 'SpeechModelStatus.ready()';
}
