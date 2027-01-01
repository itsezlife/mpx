import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/models/repository_model_source.dart';
import 'package:mpx_speech/src/models/speech_fetch_policy.dart';
import 'package:mpx_speech/src/models/speech_model_catalogue.dart';
import 'package:mpx_speech/src/models/speech_model_codec.dart';
import 'package:mpx_speech/src/models/speech_model_delivery.dart';
import 'package:mpx_speech/src/models/speech_model_file.dart';
import 'package:mpx_speech/src/models/speech_model_source.dart';
import 'package:mpx_speech/src/models/speech_model_storage.dart';

/// The models on the device: fetched from a source, checked, and kept until a
/// person deletes them.
///
/// A settings surface works with it as [SpeechModels]. A recogniser asks it
/// for files with [deliver] and goes by its [catalogue].
///
/// - A recogniser comes with what it needs: the detector and the identifier
///   before it, the paragraph model after it. It is ready with the detector.
/// - A file is fetched once for everybody who waits for it. A transfer that
///   breaks goes on from where it was, in this run or in a later one.
/// - A file whose hash is wrong, or that an engine cannot load ([discard]), is
///   deleted and not fetched again until the next start or [deleteAll].
/// - A newer revision takes the place of a file once it is in.
final class SpeechModelStore implements SpeechModels {
  /// Keeps models in [storage] and begins to look what is there; with
  /// [looksAtOnce] false not before the first [refresh] or [deliver].
  ///
  /// [source] is where they come from, the public repository unless a host has
  /// its own. [engineVersion] finds out the version of the engine
  /// (`SpeechEngine.version`): files for a newer one are not offered, and with
  /// 0 (there is no engine) nothing is. While it fails there is no list, and
  /// each look asks it again. Without it every file suits.
  ///
  /// [conditions] tells what [policy] goes by. It is asked again and again
  /// while something is fetched that nobody asked for. [onError] hears what
  /// went wrong, for a log.
  SpeechModelStore({
    required SpeechModelStorage storage,
    SpeechModelSource? source,
    this.policy = SpeechFetchPolicy.ios,
    SpeechFetchConditions Function()? conditions,
    Future<int> Function()? engineVersion,
    bool looksAtOnce = true,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) : _storage = storage,
       _source = source ?? RepositoryModelSource(),
       _conditions = conditions ?? SpeechFetchConditions.new,
       _askVersion = engineVersion,
       _onError = onError {
    if (looksAtOnce) refresh();
  }

  /// Which files are fetched without being asked for. A host sets another one
  /// when a person changes the setting.
  SpeechFetchPolicy policy;

  final SpeechModelStorage _storage;
  final SpeechModelSource _source;
  final SpeechFetchConditions Function() _conditions;
  final Future<int> Function()? _askVersion;
  final void Function(Object error, StackTrace stackTrace)? _onError;

  /// The version of the engine; null when it is not known, or every file suits.
  int? _version;

  final ValueNotifier<SpeechModelsState> _state = ValueNotifier(
    const SpeechModelsState(),
  );
  final StreamController<void> _changes = StreamController.broadcast();

  /// What the source has; empty until it answered.
  List<SpeechModelFile> _listed = const [];

  /// What is here, by hash.
  final Map<SpeechFileHash, SpeechModelFile> _installed = {};

  /// How much is here of what is not, by hash.
  final Map<SpeechFileHash, int> _parts = {};

  /// The hashes of files that were no good.
  final Set<SpeechFileHash> _broken = {};

  /// The recognisers that did not arrive when they were last asked for.
  final Set<SpeechModelId> _failed = {};

  /// What is being fetched or paused, by the recogniser it is for.
  final Map<SpeechModelId?, _Job> _jobs = {};

  /// The recognisers a person paused. It is kept over a restart.
  final Set<SpeechModelId> _paused = {};

  /// What was being fetched until the rules were against it.
  final Set<SpeechModelId?> _held = {};

  /// The transfers, by hash.
  final Map<SpeechFileHash, _Fetch> _fetches = {};

  /// What follows from [_listed], [_installed] and [_variants], made again
  /// when one of them changes: progress is told too often for it.
  SpeechModelCatalogue? _catalogue;
  List<SpeechModelLanguage>? _languages;
  int _revision = 0;

  List<SpokenLanguage> _chosen = const [];
  List<SpokenLanguage> _variants = const [];

  SpeechModelsListing _listing = SpeechModelsListing.looking;
  bool _isOpen = false;
  Future<void>? _refreshing;

  /// Deletions and choices, one after the other.
  Future<void> _writes = Future.value();
  bool _isDisposed = false;

  @override
  ValueListenable<SpeechModelsState> get state => _state;

  /// The models to choose from for a language. It changes with [state].
  SpeechModelCatalogue get catalogue => _catalogue ??= SpeechModelCatalogue.of(
    listed: _listed,
    installed: _installed.values,
    engineVersion: _version,
  );

  /// The variant a person picked of each language that has more than one.
  List<SpokenLanguage> get variants => _variants;

  // ---- For a settings surface ----

  @override
  void refresh() {
    if (_isDisposed || _refreshing != null) return;
    _refreshing = _refresh().whenComplete(() => _refreshing = null);
  }

  @override
  void download(SpokenLanguage language) {
    if (_isDisposed) return;
    final model = _state.value.modelOf(language);
    if (model == null) return;
    final status = model.update?.status ?? model.status;
    if (status is SpeechModelStatus$Absent ||
        status is SpeechModelStatus$Paused) {
      _begin(model.id, isAsked: true);
    }
  }

  @override
  void pause(SpokenLanguage language) {
    if (_isDisposed) return;
    final model = _state.value.modelOf(language);
    if (model == null) return;
    final status = model.update?.status ?? model.status;
    if (status is! SpeechModelStatus$Downloading) return;
    final job = _jobs[model.id];
    if (job == null) return;
    job.isPaused = true;
    _paused.add(model.id);
    _keepChoices();
    _stop(job);
    _tell();
  }

  @override
  void delete(SpokenLanguage language) {
    if (_isDisposed) return;
    final state = _state.value;
    final model = state.modelOf(language);
    if (model == null) return;
    if (_jobs.remove(model.id) case final job?) _stop(job);
    _failed.remove(model.id);
    _paused.remove(model.id);
    _chosen = [
      for (final chosen in _chosen)
        if (state.modelOf(chosen)?.id != model.id) chosen,
    ];
    final isLast = !_installed.values.any(
      (file) => file.kind == SpeechModelKind.recogniser && file.id != model.id,
    );
    _forget({
      for (final file in [..._installed.values, ..._listed])
        if (file.id == model.id) file.sha256,
      // What was beside the last one is no use alone.
      if (isLast && _jobs.isEmpty)
        for (final file in _installed.values) file.sha256,
    });
    _keepChoices();
    _tell();
  }

  @override
  void deleteAll() {
    if (_isDisposed) return;
    _jobs.values.forEach(_stop);
    _jobs.clear();
    _failed.clear();
    _paused.clear();
    _broken.clear();
    _chosen = const [];
    _forget({..._installed.keys, ..._parts.keys, ..._fetches.keys});
    _keepChoices();
    _tell();
  }

  @override
  void pickVariant(SpokenLanguage variant) {
    if (_isDisposed) return;
    final entry = _state.value.entryOf(variant);
    if (entry == null || !entry.variants.contains(variant)) return;
    _variants = [
      for (final other in _variants)
        if (!other.isSameBase(variant)) other,
      variant,
    ];
    _rethink();
    _keepChoices();
    _tell();
  }

  @override
  void choose(List<SpokenLanguage> languages) {
    if (_isDisposed) return;
    final state = _state.value;
    _chosen = [
      for (final language in {...languages})
        if (state.entryOf(language) != null) language,
    ];
    _keepChoices();
    _tell();
  }

  // ---- For a recogniser ----

  /// As [refresh]. Completes when it is known what there is, or the source did
  /// not answer; a look that is under way is waited for.
  Future<void> lookAgain() async {
    refresh();
    await _refreshing;
  }

  /// The files [deliver] would give at once, when they are here. Nothing is
  /// fetched for it, not even what is newer: a recogniser can get ready with
  /// them before anybody asks for a text.
  SpeechModelSet? filesOf(SpeechModelId? modelId) => _setOf(modelId);

  /// Gives the files of the recogniser [modelId], or only those that tell a
  /// language when it is null, and fetches what is missing.
  ///
  /// With [isAsked] a person waits for it: it is fetched on any network, and
  /// goes on when it was paused. Otherwise the [policy] decides, for as long as
  /// it lasts: where the rules turn against it, it stops and goes on at the
  /// next use that they let. An older
  /// revision that is here is given at once, and the newer one comes behind it
  /// where the policy lets it.
  ///
  /// Who stops listening stops waiting; what is being fetched arrives all the
  /// same.
  Stream<SpeechModelDelivery> deliver({
    SpeechModelId? modelId,
    bool isAsked = false,
  }) {
    late final StreamController<SpeechModelDelivery> out;
    StreamSubscription<void>? changes;
    SpeechModelDelivery? last;
    var hasBegun = false;

    void end(SpeechModelDelivery delivery) {
      if (out.isClosed) return;
      unawaited(changes?.cancel());
      out.add(delivery);
      unawaited(out.close());
    }

    void look() {
      if (out.isClosed) return;
      if (_setOf(modelId) case final files?) {
        end(SpeechModelDelivery.ready(files));
        if (!hasBegun) _begin(modelId, isAsked: isAsked);
        return;
      }
      if (_jobs[modelId] case final job? when !job.isPaused) {
        hasBegun = true;
        if (isAsked) job.isAsked = true;
        final next = SpeechModelDelivery.arriving(_progressOf(job));
        if (next != last) out.add(last = next);
        return;
      }
      if (hasBegun) {
        return end(
          SpeechModelDelivery.failed(
            _jobs[modelId] == null && !_held.contains(modelId)
                ? SpeechDeliveryFailure.didNotArrive
                : SpeechDeliveryFailure.notAllowed,
          ),
        );
      }
      if (_listing == SpeechModelsListing.looking) return;
      final refusal = _refusalOf(modelId, isAsked: isAsked);
      if (refusal != null) return end(SpeechModelDelivery.failed(refusal));
      hasBegun = true;
      // What it changes is looked at again.
      _begin(modelId, isAsked: isAsked);
    }

    out = StreamController(
      onListen: () {
        if (_isDisposed) {
          return end(
            const SpeechModelDelivery.failed(SpeechDeliveryFailure.unavailable),
          );
        }
        changes = _changes.stream.listen(
          (_) => look(),
          onDone: () => end(
            const SpeechModelDelivery.failed(SpeechDeliveryFailure.unavailable),
          ),
        );
        look();
        if (_listing == SpeechModelsListing.looking) refresh();
      },
      onCancel: () => changes?.cancel(),
    );
    return out.stream;
  }

  /// Deletes a file an engine could not load. It is not fetched again until
  /// the next start, unless it was only gone: another tab can delete it.
  Future<void> discard(SpeechModelData data) async {
    if (_isDisposed) return;
    final wasHere = await _storage.holds(data.sha256);
    final file = _installed[data.sha256];
    if (file == null || _isDisposed) return;
    if (wasHere) {
      _broken.add(data.sha256);
      if (file.kind == SpeechModelKind.recogniser) _failed.add(file.id);
    }
    _forget({data.sha256});
    _tell();
  }

  /// Stops everything that is being fetched; what has arrived stays.
  void dispose() {
    if (_isDisposed) return;
    _jobs.values.forEach(_stop);
    _jobs.clear();
    _isDisposed = true;
    unawaited(_changes.close());
    _state.dispose();
  }

  // ---- What there is ----

  Future<void> _refresh() async {
    final hasVersion = await _readVersion();
    if (_isDisposed) return;
    if ((_version ?? 1) <= 0) {
      _listing = SpeechModelsListing.unavailable;
      return _tell();
    }
    if (!_isOpen) {
      try {
        _read(await _storage.open());
        _isOpen = true;
      } on Object catch (error, stackTrace) {
        _onError?.call(error, stackTrace);
        _listing = SpeechModelsListing.unavailable;
        return _tell();
      }
      _listing = SpeechModelsListing.looking;
      _tell();
    } else {
      _write(_readAgain);
      await _writes;
    }
    if (!hasVersion) {
      // What is here can still be seen and deleted.
      _listing = SpeechModelsListing.failed;
      return _tell();
    }
    try {
      _listed = await _source.models();
      _rethink();
      _listing = SpeechModelsListing.listed;
      _clearAway();
    } on Object catch (error, stackTrace) {
      _onError?.call(error, stackTrace);
      if (_listing != SpeechModelsListing.listed) {
        _listing = SpeechModelsListing.failed;
      }
    }
    _tell();
  }

  /// Whether [_version] is known, or need not be.
  Future<bool> _readVersion() async {
    final ask = _askVersion;
    if (ask == null || _version != null) return true;
    if (_listing == SpeechModelsListing.failed) {
      _listing = SpeechModelsListing.looking;
      _tell();
    }
    try {
      _version = await ask();
      _rethink();
      return true;
    } on Object catch (error, stackTrace) {
      _onError?.call(error, stackTrace);
      return false;
    }
  }

  /// Finds what another tab fetched or deleted. Between two writes, so that
  /// nothing of this store's own is under way: a transfer waits for it.
  Future<void> _readAgain() async {
    if (_fetches.isNotEmpty) return;
    final before = _revision;
    final contents = await _storage.open();
    if (_revision != before || _isDisposed) return;
    _installed.clear();
    _parts.clear();
    _readFiles(contents);
  }

  void _read(SpeechStorageContents contents) {
    _readFiles(contents);
    if (contents.choices case final choices?) {
      try {
        final (:chosen, :variants, :paused) = const SpeechChoicesCodec().decode(
          choices,
        );
        _chosen = chosen;
        _variants = variants;
        _paused.addAll(paused);
      } on FormatException catch (error, stackTrace) {
        _onError?.call(error, stackTrace);
      }
    }
  }

  void _readFiles(SpeechStorageContents contents) {
    for (final MapEntry(key: sha256, value: record)
        in contents.records.entries) {
      try {
        _installed[sha256] = const SpeechModelFileCodec().decode(record);
      } on FormatException catch (error, stackTrace) {
        // Without its record nobody knows what the file is.
        _onError?.call(error, stackTrace);
        _forget({sha256});
      }
    }
    _rethink();
    _parts.addAll(contents.parts);
  }

  /// Deletes parts of revisions nobody offers any more, and what a newer
  /// revision took the place of when the app went away in between.
  void _clearAway() {
    if (_listed.isEmpty) return;
    final listed = {for (final file in _listed) file.sha256};
    _jobs.removeWhere((modelId, job) {
      final isGone =
          job.isPaused &&
          !job.files.every((file) => listed.contains(file.sha256));
      if (isGone) _paused.remove(modelId);
      return isGone;
    });
    final installed = _installed.values.toList();
    _forget({
      for (final sha256 in _parts.keys)
        if (!listed.contains(sha256) && (_fetches[sha256]?.isCancelled ?? true))
          sha256,
      for (final file in installed)
        if (!listed.contains(file.sha256) &&
            installed.any(
              (other) => other.id == file.id && listed.contains(other.sha256),
            ))
          file.sha256,
    });
  }

  /// The newest listed file of a helper's [kind].
  SpeechModelFile? _helper(SpeechModelKind kind) {
    SpeechModelFile? newest;
    for (final file in _listed) {
      if (file.kind != kind || file.version > (_version ?? file.version)) {
        continue;
      }
      if (newest == null || file.version > newest.version) newest = file;
    }
    return newest;
  }

  SpeechModelFile? _installedOf(SpeechModelKind kind) =>
      _installed.values.where((file) => file.kind == kind).firstOrNull;

  SpeechModelFile? _installedWith(SpeechModelId id) =>
      _installed.values.where((file) => file.id == id).firstOrNull;

  SpeechModelFile? _listedWith(SpeechModelId id) =>
      switch (catalogue.entryOf(id)) {
        SpeechModelEntry(:final file) when _listed.contains(file) => file,
        _ => null,
      };

  /// The files for an engine; null while one it cannot do without is missing.
  SpeechModelSet? _setOf(SpeechModelId? modelId) {
    final detector = _installedOf(SpeechModelKind.detector);
    final identifier = _installedOf(SpeechModelKind.identifier);
    final paragraphs = _installedOf(SpeechModelKind.paragraphs);
    final recogniser = modelId == null ? null : _installedWith(modelId);
    if (detector == null) return null;
    if (modelId == null ? identifier == null : recogniser == null) return null;
    SpeechModelData? dataOf(SpeechModelFile? file) =>
        file == null ? null : _storage.dataOf(file.sha256);
    return SpeechModelSet(
      recogniser: dataOf(recogniser),
      detector: _storage.dataOf(detector.sha256),
      identifier: dataOf(identifier),
      paragraphs: dataOf(paragraphs),
    );
  }

  void _tell() {
    if (_isDisposed) return;
    _state.value = _stateNow();
    _changes.add(null);
  }

  List<SpeechModelLanguage> _languagesNow() {
    final languages = <SpeechModelLanguage>[];
    for (final language in catalogue.languages) {
      final entry = catalogue.best(language)!;
      final variants = entry.variantsOf(language);
      final hasVariants = variants.length > 1;
      languages.add(
        SpeechModelLanguage(
          language: language,
          modelId: entry.file.id,
          variants: hasVariants ? variants : const [],
          variant: hasVariants
              ? entry.tagOf(language, picked: _variants)
              : null,
        ),
      );
    }
    return languages;
  }

  /// To be called with every change of what the catalogue is made of.
  void _rethink() {
    _revision++;
    _languages = _catalogue = null;
  }

  SpeechModelsState _stateNow() {
    final languages = _languages ??= _languagesNow();
    final used = {for (final language in languages) language.modelId};
    return SpeechModelsState(
      listing: _listing,
      languages: languages,
      models: [
        for (final entry in catalogue.entries)
          if (used.contains(entry.file.id)) _modelNow(entry.file.id),
      ],
      chosen: [
        for (final chosen in _chosen)
          if (languages.any((entry) => entry.language.isSameBase(chosen)))
            chosen,
      ],
    );
  }

  SpeechModel _modelNow(SpeechModelId id) {
    final here = _installedWith(id);
    final listed = _listedWith(id);
    final isReady =
        here != null && _installedOf(SpeechModelKind.detector) != null;
    if (!isReady) {
      final file = listed ?? here!;
      return SpeechModel(
        id: id,
        size: _sizeNow(file),
        status: _statusNow(file),
      );
    }
    final isNewest = listed == null || listed.sha256 == here.sha256;
    return SpeechModel(
      id: id,
      size: here.size,
      status: const SpeechModelStatus.ready(),
      update: isNewest
          ? null
          : SpeechModelUpdate(
              size: _sizeNow(listed),
              status: _statusNow(listed),
            ),
    );
  }

  /// The bytes a download of the newest [file] of a model comes to, with what
  /// it needs beside it. It is the total such a download tells.
  int _sizeNow(SpeechModelFile file) {
    final job = _jobs[file.id] ?? _Job(_wanted(file.id, isAsked: true));
    final SpeechDownload(:total) = _progressOf(job);
    // Nothing to fetch is offered, as without a list.
    return total == 0 ? file.size : total;
  }

  /// How far the newest [file] of a model is.
  SpeechModelStatus _statusNow(SpeechModelFile file) {
    if (_jobs[file.id] case final job?) {
      final progress = _progressOf(job);
      return job.isPaused
          ? SpeechModelStatus.paused(progress)
          : SpeechModelStatus.downloading(progress);
    }
    if (_failed.contains(file.id)) {
      return const SpeechModelStatus.absent(hasFailed: true);
    }
    if ((_parts[file.sha256] ?? 0) > 0 || _paused.contains(file.id)) {
      return SpeechModelStatus.paused(
        _progressOf(_Job(_wanted(file.id, isAsked: true))),
      );
    }
    return const SpeechModelStatus.absent();
  }

  SpeechDownload _progressOf(_Job job) {
    var received = 0;
    var total = 0;
    for (final file in job.counted) {
      total += file.size;
      received += _installed.containsKey(file.sha256)
          ? file.size
          : _parts[file.sha256] ?? 0;
    }
    return SpeechDownload(received: received, total: total);
  }

  // ---- Fetching ----

  /// What is not here in its newest revision, as far as it may be fetched.
  List<SpeechModelFile> _wanted(
    SpeechModelId? modelId, {
    required bool isAsked,
  }) {
    late final conditions = _conditions();
    bool isWanted(SpeechModelFile file, {required bool isUpdate}) =>
        !_installed.containsKey(file.sha256) &&
        (isAsked ||
            policy.allows(
              file.kind,
              isUpdate: isUpdate,
              conditions: conditions,
            ));
    SpeechModelFile? helper(SpeechModelKind kind) => switch (_helper(kind)) {
      final file? when isWanted(file, isUpdate: _installedOf(kind) != null) =>
        file,
      _ => null,
    };
    final recogniser = modelId == null ? null : _listedWith(modelId);
    return [
      ?helper(SpeechModelKind.detector),
      ?helper(SpeechModelKind.identifier),
      if (recogniser != null &&
          isWanted(recogniser, isUpdate: _installedWith(modelId!) != null))
        recogniser,
      ?helper(SpeechModelKind.paragraphs),
    ];
  }

  /// Why what is missing will not be fetched; null when it will.
  SpeechDeliveryFailure? _refusalOf(
    SpeechModelId? modelId, {
    required bool isAsked,
  }) {
    if (_listing == SpeechModelsListing.unavailable) {
      return SpeechDeliveryFailure.unavailable;
    }
    bool isHere(SpeechModelKind kind) => _installedOf(kind) != null;
    final missing = [
      if (!isHere(SpeechModelKind.detector)) _helper(SpeechModelKind.detector),
      if (modelId == null)
        _helper(SpeechModelKind.identifier)
      else if (_installedWith(modelId) == null)
        _listedWith(modelId),
    ];
    if (missing.contains(null)) return SpeechDeliveryFailure.notOffered;
    if (isAsked) return null;
    final isPaused = _paused.contains(modelId);
    final wanted = _wanted(modelId, isAsked: false);
    return isPaused || !missing.every(wanted.contains)
        ? SpeechDeliveryFailure.notAllowed
        : null;
  }

  void _begin(SpeechModelId? modelId, {required bool isAsked}) {
    if (isAsked && _paused.remove(modelId)) _keepChoices();
    if (_jobs[modelId] case final job?) {
      if (!isAsked) return;
      job.isAsked = true;
      if (job.isPaused) {
        job.isPaused = false;
        unawaited(_run(modelId, job..goesOn()));
      }
      return;
    }
    if (_paused.contains(modelId)) return;
    final files = _wanted(modelId, isAsked: isAsked);
    if (files.isEmpty) return;
    final job = _jobs[modelId] = _Job(files, isAsked: isAsked);
    _failed.remove(modelId);
    _held.remove(modelId);
    unawaited(_run(modelId, job));
  }

  Future<void> _run(SpeechModelId? modelId, _Job job) async {
    final stopped = job.stopped;
    final failed = Completer<void>();

    bool isNeeded(SpeechModelFile file) =>
        file.kind.isRequired ||
        file.kind == SpeechModelKind.recogniser ||
        modelId == null && file.kind == SpeechModelKind.identifier;

    Future<void> bring(SpeechModelFile file) async {
      if (_installed.containsKey(file.sha256)) return;
      final fetch = _fetchOf(file)..holders.add(job);
      final hasArrived = await Future.any([
        fetch.done.future,
        stopped.future.then((_) => false),
        failed.future.then((_) => false),
      ]);
      if (stopped.isCompleted || failed.isCompleted) return;
      if (hasArrived) return _tell();
      if (isNeeded(file)) failed.complete();
    }

    _tell();
    if (job.counted.any(
      (file) => isNeeded(file) && _broken.contains(file.sha256),
    )) {
      // The others would be fetched for nothing.
      failed.complete();
    } else {
      // Side by side: the wait for each answer is longer than a small file
      // takes.
      await Future.wait(job.counted.map(bring));
    }
    if (stopped.isCompleted) return;
    if (failed.isCompleted) {
      if (modelId != null) _failed.add(modelId);
      _letGo(job);
    } else {
      // Nobody waits for the rest, so it does not take from what is waited for.
      for (final file in job.files) {
        if (!job.counted.contains(file)) await bring(file);
        if (stopped.isCompleted) return;
      }
    }
    _jobs.remove(modelId);
    _tell();
  }

  /// Lets go of what [job] waits for. What nobody else waits for stops.
  void _stop(_Job job) {
    if (!job.stopped.isCompleted) job.stopped.complete();
    _letGo(job);
  }

  /// Ends what is fetched for [job] alone.
  void _letGo(_Job job) {
    for (final fetch in _fetches.values) {
      if (fetch.holders.remove(job) && fetch.holders.isEmpty) fetch.cancel();
    }
  }

  /// Whether somebody who waits for [fetch] asked for it, or the rules still let
  /// it come by itself.
  bool _mayGoOn(_Fetch fetch) {
    if (fetch.holders.any((job) => job.isAsked)) return true;
    final conditions = _conditions();
    // Without a network it breaks by itself, and holds out as the policy says.
    if (conditions.network == SpeechNetwork.none) {
      return policy.whileSavingPower || !conditions.isSavingPower;
    }
    final file = fetch.file;
    final before = file.kind == SpeechModelKind.recogniser
        ? _installedWith(file.id)
        : _installedOf(file.kind);
    return policy.allows(
      file.kind,
      isUpdate: before != null,
      conditions: conditions,
    );
  }

  /// Stops [fetch] and everything that waits for it, until the next use.
  void _hold(_Fetch fetch) {
    for (final MapEntry(key: modelId, value: job) in _jobs.entries.toList()) {
      if (!fetch.holders.contains(job)) continue;
      _jobs.remove(modelId);
      _held.add(modelId);
      _stop(job);
    }
    _tell();
  }

  _Fetch _fetchOf(SpeechModelFile file) {
    final before = _fetches[file.sha256];
    if (before != null && !before.isCancelled) return before;
    final fetch = _fetches[file.sha256] = _Fetch(file);
    unawaited(_transfer(fetch, after: before));
    return fetch;
  }

  /// Brings the file of [fetch] and never fails.
  Future<void> _transfer(_Fetch fetch, {_Fetch? after}) async {
    final file = fetch.file;
    final sha256 = file.sha256;
    // The writes so far: a later one may wait for this very transfer.
    final writes = _writes;
    var hasArrived = false;
    try {
      await after?.done.future;
      await writes;
      hasArrived =
          !_broken.contains(sha256) &&
          await _storage.alone(sha256, () async {
            // Another tab may have brought it.
            if (await _storage.holds(sha256)) return true;
            if (!await _bring(fetch)) return false;
            await _storage.land(
              file,
              record: const SpeechModelFileCodec().encode(file),
            );
            return true;
          });
    } on SpeechModelBroken catch (error, stackTrace) {
      _onError?.call(error, stackTrace);
      _broken.add(sha256);
      _forget({sha256});
    } on Object catch (error, stackTrace) {
      _onError?.call(error, stackTrace);
    }
    if (identical(_fetches[sha256], fetch)) _fetches.remove(sha256);
    if (hasArrived && !fetch.isForgotten) _install(file);
    fetch.done.complete(hasArrived && !fetch.isForgotten);
    if (hasArrived && !_isDisposed) _tell();
  }

  void _install(SpeechModelFile file) {
    final before = [
      for (final other in _installed.values)
        if (other.kind == file.kind &&
            (other.id == file.id || file.kind != SpeechModelKind.recogniser))
          other.sha256,
    ];
    _parts.remove(file.sha256);
    _installed[file.sha256] = file;
    _rethink();
    // A pause that came while the last file landed.
    _jobs.removeWhere(
      (_, job) =>
          job.isPaused &&
          job.counted.every((file) => _installed.containsKey(file.sha256)),
    );
    if (_paused.remove(file.id)) _keepChoices();
    _forget(before.toSet()..remove(file.sha256));
  }

  /// Fetches what is missing of the part; whether it is whole then.
  Future<bool> _bring(_Fetch fetch) async {
    final file = fetch.file;
    var breaks = 0;
    while (!fetch.isCancelled) {
      final part = await _storage.part(file.sha256);
      final before = part.length;
      try {
        _came(fetch, before);
        if (before < file.size) {
          _mayGoOn(fetch) ? await _readInto(part, fetch) : _hold(fetch);
        }
      } finally {
        await part.close();
        _came(fetch, part.length);
      }
      if (part.length == file.size) return true;
      if (part.length > file.size) throw const SpeechModelBroken();
      if (part.length > before) breaks = 0;
      final waits = policy.goesOnAfter;
      if (fetch.isCancelled || breaks == waits.length) return false;
      await fetch.wait(waits[breaks++]);
    }
    return false;
  }

  void _came(_Fetch fetch, int length) {
    if (!fetch.isForgotten) _parts[fetch.file.sha256] = length;
  }

  /// Puts what the source gives at the end of [part], until it ends, breaks or
  /// is cancelled. Fails only when the storage does.
  Future<void> _readInto(SpeechModelPart part, _Fetch fetch) async {
    final file = fetch.file;
    final sinceTold = Stopwatch()..start();
    final StreamIterator<List<int>> pieces;
    try {
      pieces = StreamIterator(_source.read(file, offset: part.length));
    } on Object catch (error, stackTrace) {
      _onError?.call(error, stackTrace);
      return;
    }
    fetch.pieces = pieces;
    try {
      while (true) {
        final bool hasMore;
        try {
          hasMore = await pieces.moveNext().timeout(policy.stalledAfter);
        } on Object catch (error, stackTrace) {
          _onError?.call(error, stackTrace);
          return;
        }
        if (!hasMore || fetch.isCancelled) return;
        await part.add(pieces.current);
        _came(fetch, part.length);
        if (part.length > file.size) return;
        if (part.length < file.size && !_mayGoOn(fetch)) return _hold(fetch);
        if (sinceTold.elapsed >= policy.tellsEvery) {
          sinceTold.reset();
          _tell();
        }
      }
    } finally {
      fetch.pieces = null;
      // A source that does not let go is not waited for.
      pieces.cancel().ignore();
    }
  }

  // ---- Deleting ----

  /// Forgets the files with these hashes at once, and deletes them when
  /// nothing writes them any more.
  void _forget(Set<SpeechFileHash> hashes) {
    _rethink();
    for (final sha256 in hashes) {
      _installed.remove(sha256);
      _parts.remove(sha256);
      final fetch = _fetches[sha256]?..forget();
      _write(() async {
        await fetch?.done.future;
        await _storage.remove(sha256);
      });
    }
  }

  void _keepChoices() {
    final choices = const SpeechChoicesCodec().encode((
      chosen: _chosen,
      variants: _variants,
      paused: [..._paused],
    ));
    _write(() => _storage.keepChoices(choices));
  }

  void _write(Future<void> Function() work) {
    _writes = _writes.then((_) => work()).catchError((
      Object error,
      StackTrace stackTrace,
    ) {
      _onError?.call(error, stackTrace);
    });
  }
}

/// What is fetched for one recogniser.
final class _Job {
  _Job(this.files, {this.isAsked = false});

  final List<SpeechModelFile> files;

  /// Whether a person asked for it. Otherwise it goes on only as long as the
  /// rules let it.
  bool isAsked;

  bool isPaused = false;

  /// Completes when it is paused or called off.
  Completer<void> stopped = Completer();

  void goesOn() => stopped = Completer();

  /// The files its progress is about. The paragraphs are waited for by nobody.
  Iterable<SpeechModelFile> get counted =>
      files.where((file) => file.kind != SpeechModelKind.paragraphs);
}

/// One transfer, for every job that waits for the file.
final class _Fetch {
  _Fetch(this.file);

  final SpeechModelFile file;
  final Set<_Job> holders = {};

  /// Whether the file is here in the end.
  final Completer<bool> done = Completer();

  StreamIterator<List<int>>? pieces;
  final Completer<void> _cancelled = Completer();

  bool get isCancelled => _cancelled.isCompleted;

  /// Whether the file is not wanted any more, should it still arrive.
  bool isForgotten = false;

  void cancel() {
    if (isCancelled) return;
    _cancelled.complete();
    pieces?.cancel().ignore();
  }

  void forget() {
    isForgotten = true;
    cancel();
  }

  /// Waits for [time], or until it is cancelled.
  Future<void> wait(Duration time) {
    final waited = Completer<void>();
    final timer = Timer(time, waited.complete);
    return Future.any([
      waited.future,
      _cancelled.future,
    ]).whenComplete(timer.cancel);
  }
}
