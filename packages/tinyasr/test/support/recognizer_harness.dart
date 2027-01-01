import 'dart:typed_data';

import 'package:tinyasr/testing.dart';
import 'package:tinyasr/tinyasr.dart';

import 'library_suite.dart';
import 'speech_files.dart';

/// The real recogniser over real models.
final class ModelsHarness implements TinyasrRecognizerHarness {
  ModelsHarness._(this._create, this._models, this.speech);

  /// Takes the models from [fixtures]; [create] makes the recogniser.
  static Future<ModelsHarness> open(
    SpeechFixtures fixtures,
    TinyasrRecognizer Function() create,
  ) async => ModelsHarness._(create, {
    for (final name in ['en-ru-uk.tzf', 'silero_vad.onnx', 'tinylid.bin'])
      name: await fixtures.model(name),
  }, await fixtures.speech(SpeechFile.twoSentences));

  final TinyasrRecognizer Function() _create;
  final Map<String, TinyasrModelData> _models;

  @override
  TinyasrRecognizer create() => _create();

  @override
  TinyasrModelData get recognizer => _models['en-ru-uk.tzf']!;

  @override
  TinyasrModelData get voiceDetector => _models['silero_vad.onnx']!;

  @override
  TinyasrModelData get identifier => _models['tinylid.bin']!;

  @override
  TinyasrModelData get refused => TinyasrModelData.bytes(Uint8List(1000));

  @override
  String get language => 'ru';

  @override
  final Float32List speech;
}
