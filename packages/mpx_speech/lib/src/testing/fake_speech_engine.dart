import 'package:flutter/foundation.dart';
import 'package:mpx_speech/src/engine/speech_engine.dart';
import 'package:mpx_speech/src/engine/speech_engine_policy.dart';
import 'package:mpx_speech/src/engine/speech_processor.dart';
import 'package:mpx_speech/src/models/speech_model_delivery.dart';
import 'package:mpx_speech/src/models/speech_model_file.dart';
import 'package:mpx_speech/src/models/speech_model_storage.dart';
import 'package:tinyasr/testing.dart';

/// A [SpeechEngine] over a made-up library, with the device in a test's hands.
///
/// Only the library is not real ([library]): the turns, the memory and the
/// order of the work are.
final class FakeSpeechEngine {
  /// Creates it. [discard] is the store's, where a test has one; what is
  /// discarded is in [discarded] in any case.
  FakeSpeechEngine({
    SpeechEnginePolicy policy = const SpeechEnginePolicy(),
    Future<void> Function(SpeechModelData file)? discard,
    FakeTinyasr? library,
  }) : library = library ?? FakeTinyasr() {
    engine = SpeechEngine(
      policy: policy,
      processor: const SpeechProcessor(),
      isHot: isHot,
      memoryWarning: _memoryWarning,
      onError: (error, _) => errors.add(error),
      discard: (file) async {
        discarded.add(file);
        await discard?.call(file);
      },
      open: (setup) {
        setups.add(setup);
        return this.library.recognizer();
      },
    );
  }

  /// What is heard in any sound, and how much of it is in memory.
  final FakeTinyasr library;

  /// The engine.
  late final SpeechEngine engine;

  /// Whether the device has to cool.
  final ValueNotifier<bool> isHot = ValueNotifier(false);

  final _Warning _memoryWarning = _Warning();

  /// How each engine was started, oldest first.
  final List<SpeechEngineSetup> setups = [];

  /// The files that did not load.
  final List<SpeechModelData> discarded = [];

  /// What went wrong with a file.
  final List<Object> errors = [];

  /// The system says that memory is short.
  void warnOfMemory() => _memoryWarning.tell();

  /// A set of files that load: the recogniser is called [id], and another one
  /// is another model.
  static SpeechModelSet filesOf(
    String id, {
    bool hasIdentifier = true,
    bool hasParagraphs = false,
  }) => SpeechModelSet(
    recogniser: fileOf(id),
    detector: fileOf('detector'),
    identifier: hasIdentifier ? fileOf('identifier') : null,
    paragraphs: hasParagraphs ? fileOf('paragraphs') : null,
  );

  /// A file that loads.
  static SpeechModelData fileOf(String id) => SpeechModelData(
    sha256: SpeechFileHash(id),
    path: '/models/$id',
    read: () async => Uint8List(8),
  );
}

final class _Warning extends ChangeNotifier {
  void tell() => notifyListeners();
}
