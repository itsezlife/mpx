/// Downloads the models the tests of recognition need, each pinned by its
/// hash, and unpacks them into a folder. From the package root:
///
/// ```sh
/// dart tool/fetch_models.dart <folder>
/// TINYASR_TEST_MODELS=<folder> dart test test/library
/// ```
///
/// About 40 MB. What is there already is kept. A model never goes into the
/// repository.
library;

import 'dart:io';

import 'package:crypto/crypto.dart';

const _revision = 'e536ec4abc61625b162a37275b9bdb6b23c1cc5d';
const _base =
    'https://huggingface.co/TelegramMessenger/TinyASR/resolve/$_revision/models/';

/// The SHA-256 of each file as it is served, compressed.
const _models = {
  'en-ru-uk.tzf':
      '5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53',
  'silero_vad.onnx':
      '4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13',
  'tinylid.bin':
      '40237963d6012b31ac8a62a3efe887f0a1a1a07ed6dd99bf0b3e48b739029876',
  'tinypar.tpar':
      'cc84c450dd4e4fd84932e09f1e4154cced22ce2026a2e949d26ceeca072a4d50',
};

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('usage: dart tool/fetch_models.dart <folder>');
    exitCode = 64;
    return;
  }
  final folder = Directory(args.single)..createSync(recursive: true);
  final client = HttpClient();
  try {
    for (final MapEntry(key: name, value: hash) in _models.entries) {
      final file = File('${folder.path}/$name');
      if (file.existsSync()) continue;
      final request = await client.getUrl(Uri.parse('$_base$name.gz'));
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('${response.statusCode} for $name');
      }
      final packed = [await for (final part in response) ...part];
      final found = sha256.convert(packed).toString();
      if (found != hash) {
        throw FormatException('$name is another file: $found');
      }
      // A run that is cut short leaves no half of a model under its name.
      File('${file.path}.part')
        ..writeAsBytesSync(gzip.decode(packed))
        ..renameSync(file.path);
      stdout.writeln('$name: ${file.lengthSync()} bytes');
    }
  } finally {
    client.close();
  }
}
