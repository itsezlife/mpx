import 'dart:io';
import 'dart:typed_data';

import 'package:tinyasr/tinyasr.dart';

import 'library_suite.dart';
import 'speech_files.dart';

/// The fixtures on a device with files. The models are where
/// `TINYASR_TEST_MODELS` says; `tool/fetch_models.dart` downloads them.
final class SpeechFixtures$VM implements SpeechFixtures {
  /// Creates the fixtures; [asBytes] gives models as bytes.
  const SpeechFixtures$VM({this.asBytes = false});

  /// Whether a model is read here and not by the library.
  final bool asBytes;

  static final String? _models = Platform.environment['TINYASR_TEST_MODELS'];

  @override
  Future<String?> get missing async =>
      _models == null ? 'no models: TINYASR_TEST_MODELS names no folder' : null;

  @override
  Future<TinyasrModelData> model(String name) async => asBytes
      ? TinyasrModelData.bytes(await File('$_models/$name').readAsBytes())
      : TinyasrModelData.file('$_models/$name');

  @override
  Future<Float32List> speech(SpeechFile speech) async => SpeechFile.samplesOf(
    await File('test/files/${speech.fileName}').readAsBytes(),
  );
}
