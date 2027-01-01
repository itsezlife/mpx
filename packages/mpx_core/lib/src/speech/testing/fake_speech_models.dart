import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/speech/speech_download.dart';
import 'package:mpx_core/src/speech/speech_models.dart';
import 'package:mpx_core/src/speech/spoken_language.dart';

/// A [SpeechModels] without a file: a test lets what is asked for arrive.
final class FakeSpeechModels implements SpeechModels {
  /// Creates models that are listed already, unless [state] says otherwise.
  FakeSpeechModels({SpeechModelsState state = sample})
    : _state = ValueNotifier(state);

  /// Two languages that share a model, and one with a model of its own and two
  /// ways to be written.
  static const SpeechModelsState sample = SpeechModelsState(
    listing: SpeechModelsListing.listed,
    models: [
      SpeechModel(id: SpeechModelId('shared'), size: 1000),
      SpeechModel(id: SpeechModelId('own'), size: 500),
    ],
    languages: [
      SpeechModelLanguage(
        language: SpokenLanguage('en'),
        modelId: SpeechModelId('shared'),
      ),
      SpeechModelLanguage(
        language: SpokenLanguage('de'),
        modelId: SpeechModelId('shared'),
      ),
      SpeechModelLanguage(
        language: SpokenLanguage('uz'),
        modelId: SpeechModelId('own'),
        variants: [SpokenLanguage('uz-Latn'), SpokenLanguage('uz-Cyrl')],
        variant: SpokenLanguage('uz-Latn'),
      ),
    ],
  );

  final ValueNotifier<SpeechModelsState> _state;

  /// How often the list was asked for.
  int refreshes = 0;

  @override
  ValueListenable<SpeechModelsState> get state => _state;

  // ---- What a test does ----

  /// Puts [state] in the place of what there is.
  set shown(SpeechModelsState state) => _state.value = state;

  /// Lets [bytes] more of everything that downloads arrive, or all of it.
  void arrive([int? bytes]) => _each((model) {
    SpeechModelStatus after(SpeechModelStatus status) => switch (status) {
      SpeechModelStatus$Downloading(:final download) => () {
        final received = download.received + (bytes ?? download.total);
        return received >= download.total
            ? const SpeechModelStatus.ready()
            : SpeechModelStatus.downloading(
                SpeechDownload(received: received, total: download.total),
              );
      }(),
      _ => status,
    };
    final update = model.update;
    if (update == null) return model.copyWith(status: after(model.status));
    final status = after(update.status);
    return status is SpeechModelStatus$Ready
        ? model.copyWith(size: update.size, update: () => null)
        : model.copyWith(
            update: () => SpeechModelUpdate(size: update.size, status: status),
          );
  });

  /// Breaks everything that downloads.
  void fail() => _each(
    (model) => _isLoading(_statusOf(model))
        ? _with(model, const SpeechModelStatus.absent(hasFailed: true))
        : model,
  );

  /// There is a newer file of [size] bytes for every model that is here.
  void offerUpdates({int size = 1200}) => _each(
    (model) => model.isReady
        ? model.copyWith(update: () => SpeechModelUpdate(size: size))
        : model,
  );

  // ---- What a settings surface does ----

  @override
  void refresh() => refreshes++;

  @override
  void download(SpokenLanguage language) => _of(language, (model) {
    final from = switch (_statusOf(model)) {
      SpeechModelStatus$Absent() => 0,
      SpeechModelStatus$Paused(:final download) => download.received,
      SpeechModelStatus$Downloading() || SpeechModelStatus$Ready() => null,
    };
    if (from == null) return model;
    final total = model.update?.size ?? model.size;
    return _with(
      model,
      SpeechModelStatus.downloading(
        SpeechDownload(received: from, total: total),
      ),
    );
  });

  @override
  void pause(SpokenLanguage language) => _of(
    language,
    (model) => switch (_statusOf(model)) {
      SpeechModelStatus$Downloading(:final download) => _with(
        model,
        SpeechModelStatus.paused(download),
      ),
      _ => model,
    },
  );

  @override
  void delete(SpokenLanguage language) {
    final gone = _state.value.entryOf(language)?.modelId;
    if (gone == null) return;
    _of(language, _without);
    _choose((chosen) => _state.value.entryOf(chosen)?.modelId != gone);
  }

  @override
  void deleteAll() {
    _each(_without);
    _choose((_) => false);
  }

  @override
  void pickVariant(SpokenLanguage variant) =>
      _state.value = _state.value.copyWith(
        languages: [
          for (final entry in _state.value.languages)
            entry.variants.contains(variant)
                ? SpeechModelLanguage(
                    language: entry.language,
                    modelId: entry.modelId,
                    variants: entry.variants,
                    variant: variant,
                  )
                : entry,
        ],
      );

  @override
  void choose(List<SpokenLanguage> languages) =>
      _state.value = _state.value.copyWith(
        chosen: [
          for (final language in {...languages})
            if (_state.value.entryOf(language) != null) language,
        ],
      );

  static SpeechModel _without(SpeechModel model) => model.copyWith(
    status: const SpeechModelStatus.absent(),
    update: () => null,
  );

  static bool _isLoading(SpeechModelStatus status) =>
      status is SpeechModelStatus$Downloading;

  /// What a download changes: the update, or the model itself.
  static SpeechModelStatus _statusOf(SpeechModel model) =>
      model.update?.status ?? model.status;

  static SpeechModel _with(SpeechModel model, SpeechModelStatus status) =>
      switch (model.update) {
        SpeechModelUpdate(:final size) => model.copyWith(
          update: () => SpeechModelUpdate(size: size, status: status),
        ),
        null => model.copyWith(status: status),
      };

  void _choose(bool Function(SpokenLanguage language) keeps) => _state.value =
      _state.value.copyWith(chosen: _state.value.chosen.where(keeps).toList());

  void _of(
    SpokenLanguage language,
    SpeechModel Function(SpeechModel model) change,
  ) {
    final id = _state.value.entryOf(language)?.modelId;
    _each((model) => model.id == id ? change(model) : model);
  }

  void _each(SpeechModel Function(SpeechModel model) change) => _state.value =
      _state.value.copyWith(models: _state.value.models.map(change).toList());
}
