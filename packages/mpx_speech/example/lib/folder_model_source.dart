import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/mpx_speech.dart';

/// Offers the models in a folder, as `tinyasr`'s `tool/fetch_models.dart` puts
/// them there.
final class FolderModelSource implements SpeechModelSource {
  /// Offers what is in [folder].
  const FolderModelSource(this.folder);

  /// Where they are.
  final String folder;

  static const _files = {
    'silero_vad.onnx': SpeechModelKind.detector,
    'tinylid.bin': SpeechModelKind.identifier,
    'en-ru-uk.tzf': SpeechModelKind.recogniser,
    'tinypar.tpar': SpeechModelKind.paragraphs,
  };

  @override
  Future<List<SpeechModelFile>> models() async => [
    for (final MapEntry(key: name, value: kind) in _files.entries)
      SpeechModelFile.checked(
        id: SpeechModelId(name.split('.').first),
        kind: kind,
        version: 1,
        size: await File('$folder/$name').length(),
        sha256: '${await sha256.bind(File('$folder/$name').openRead()).first}',
        languages: kind == SpeechModelKind.recogniser
            ? const [
                SpokenLanguage('en'),
                SpokenLanguage('ru'),
                SpokenLanguage('uk'),
              ]
            : const [],
        location: '$folder/$name',
      ),
  ];

  @override
  Stream<List<int>> read(SpeechModelFile file, {int offset = 0}) =>
      File(file.location).openRead(offset);
}
