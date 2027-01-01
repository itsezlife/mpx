import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/clip/device_clip_recogniser.dart';
import 'package:mpx_speech/src/device/device_speech_policy.dart';
import 'package:mpx_speech/src/engine/speech_engine.dart';
import 'package:mpx_speech/src/engine/speech_engine_policy.dart';
import 'package:mpx_speech/src/engine/speech_processor.dart';
import 'package:mpx_speech/src/live/device_record_recogniser.dart';
import 'package:mpx_speech/src/live/last_heard_language.dart';
import 'package:mpx_speech/src/models/speech_fetch_policy.dart';
import 'package:mpx_speech/src/models/speech_model_source.dart';
import 'package:mpx_speech/src/models/speech_model_storage.dart';
import 'package:mpx_speech/src/models/speech_model_store.dart';
import 'package:tinyasr/tinyasr.dart';

/// Speech turned into text on this device: one engine, its models, and the two
/// recognisers over both. One for the app, made with it and disposed of when it
/// closes.
///
/// It is there at once, and nothing is opened, read or fetched before [start]
/// or the first use. Whether the device has an engine shows then: each part
/// follows by itself. An engine that only did not open is tried again at the
/// next use (`SpeechEnginePolicy.opensAgainAfter`).
abstract interface class DeviceSpeech {
  /// Composes it over the models in [storage], by [policy].
  ///
  /// The host gives what it knows of the device:
  ///
  /// - [conditions]: the network and the power, for what comes by itself
  /// - [isHot]: the device has to cool; [memoryWarning]: its memory is short
  /// - [codec] reads Ogg/Opus, and [sounds] every other file
  /// - [candidates]: the languages a recording is likely in, likeliest first
  /// - [lastHeard] keeps the one of live speech; [isKeyboardUp] says whether
  ///   the keyboard's language comes before it
  /// - [source]: where the models come from, the public repository without it;
  ///   [web]: where a page finds the engine's files
  ///
  /// [onError] hears what went wrong, for a log. [open] and [processor] stand
  /// in for the library and the device, for a test.
  factory DeviceSpeech({
    required DeviceSpeechPolicy policy,
    required SpeechModelStorage storage,
    SpeechModelSource? source,
    SpeechFetchConditions Function()? conditions,
    ValueListenable<bool>? isHot,
    Listenable? memoryWarning,
    OggOpusCodec? codec,
    ClipSounds? sounds,
    List<SpokenLanguage> Function()? candidates,
    LastHeardLanguage? lastHeard,
    ValueGetter<bool>? isKeyboardUp,
    TinyasrWebFiles web,
    void Function(Object error, StackTrace stackTrace)? onError,
    TinyasrRecognizer Function(SpeechEngineSetup setup)? open,
    SpeechProcessor? processor,
  }) = _DeviceSpeech;

  /// Where nothing can be kept, and so nothing is heard.
  const factory DeviceSpeech.none() = _NoSpeech;

  /// Hears recordings. On a device without an engine it refuses them once that
  /// is known; what is asked of it before waits.
  ClipRecogniser get recogniser;

  /// Writes down who speaks now. Null until the device is known, and for good
  /// where there is no engine or nothing can be kept.
  ValueListenable<RecordRecogniser?> get live;

  /// The models, for a settings surface; null where none can be kept.
  SpeechModels? get models;

  /// Finds out what there is: the engine and the models. Completes when that is
  /// known. Nothing is fetched for it.
  Future<void> start();

  /// Ends what is heard and lets everything go. Idempotent.
  Future<void> dispose();
}

final class _DeviceSpeech implements DeviceSpeech {
  _DeviceSpeech({
    required DeviceSpeechPolicy policy,
    required SpeechModelStorage storage,
    SpeechModelSource? source,
    SpeechFetchConditions Function()? conditions,
    ValueListenable<bool>? isHot,
    Listenable? memoryWarning,
    OggOpusCodec? codec,
    ClipSounds? sounds,
    List<SpokenLanguage> Function()? candidates,
    LastHeardLanguage? lastHeard,
    ValueGetter<bool>? isKeyboardUp,
    TinyasrWebFiles web = const TinyasrWebFiles(),
    void Function(Object error, StackTrace stackTrace)? onError,
    TinyasrRecognizer Function(SpeechEngineSetup setup)? open,
    SpeechProcessor? processor,
  }) {
    _engine = SpeechEngine(
      policy: policy.engine,
      discard: (file) => _store.discard(file),
      processor: processor,
      isHot: isHot,
      memoryWarning: memoryWarning,
      web: web,
      onError: onError,
      open: open,
    );
    _store = SpeechModelStore(
      storage: storage,
      source: source,
      policy: policy.fetches,
      engineVersion: _engine.version,
      looksAtOnce: false,
      conditions: conditions,
      onError: onError,
    );
    recogniser = DeviceClipRecogniser(
      engine: _engine,
      models: _store,
      codec: codec,
      sounds: sounds,
      candidates: candidates,
      rules: policy.live.language,
      policy: policy.clips,
      onError: onError,
    );
    _writer = DeviceRecordRecogniser(
      engine: _engine,
      models: _store,
      policy: policy.live,
      lastHeard: lastHeard,
      isKeyboardUp: isKeyboardUp,
      onError: onError,
    );
    _engine.availability.addListener(_onEngine);
    _store.state.addListener(_look);
  }

  late final SpeechEngine _engine;
  late final SpeechModelStore _store;
  late final DeviceRecordRecogniser _writer;
  final ValueNotifier<RecordRecogniser?> _live = ValueNotifier(null);
  Future<void>? _disposed;

  @override
  late final DeviceClipRecogniser recogniser;

  @override
  ValueListenable<RecordRecogniser?> get live => _live;

  @override
  SpeechModels get models => _store;

  @override
  Future<void> start() => _store.lookAgain();

  /// The list failed with the engine; it can be had now.
  void _onEngine() {
    final isThere = _engine.availability.value is TinyasrAvailable;
    if (isThere && _store.state.value.listing == SpeechModelsListing.failed) {
      _store.refresh();
    }
    _look();
  }

  void _look() {
    final mayWrite = switch (_engine.availability.value) {
      TinyasrAvailable() => true,
      TinyasrUnavailable(:final mayOpenLater) => mayOpenLater,
      null => false,
    };
    final keepsModels =
        _store.state.value.listing != SpeechModelsListing.unavailable;
    _live.value = mayWrite && keepsModels ? _writer : null;
  }

  @override
  Future<void> dispose() => _disposed ??= () async {
    _engine.availability.removeListener(_onEngine);
    _store.state.removeListener(_look);
    _live.value = null;
    await recogniser.dispose();
    await _engine.dispose();
    _store.dispose();
    _live.dispose();
  }();
}

final class _NoSpeech implements DeviceSpeech {
  const _NoSpeech();

  @override
  ClipRecogniser get recogniser => const _NoRecogniser();

  @override
  ValueListenable<RecordRecogniser?> get live => const _NeverLive();

  @override
  SpeechModels? get models => null;

  @override
  Future<void> start() async {}

  @override
  Future<void> dispose() async {}
}

/// Null, and never anything else: there is nothing to let go of.
final class _NeverLive implements ValueListenable<RecordRecogniser?> {
  const _NeverLive();

  @override
  RecordRecogniser? get value => null;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

final class _NoRecogniser implements ClipRecogniser {
  const _NoRecogniser();

  static final Listenable _never = Listenable.merge(const []);

  @override
  Listenable get refusals => _never;

  @override
  SpeechFailure refusalOf(SpokenClip clip) => const SpeechFailure.unavailable();

  @override
  Stream<ClipHearing> hear(SpokenClip clip, {SpokenLanguage? language}) =>
      Stream.value(ClipHearing.failed(refusalOf(clip)));
}
