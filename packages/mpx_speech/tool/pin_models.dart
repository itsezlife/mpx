// Writes lib/src/models/pinned_speech_models.dart from the public repository of
// the models, as it is at one revision:
//
//   dart run tool/pin_models.dart            # the newest revision
//   dart run tool/pin_models.dart <revision>
//
// Sizes and hashes are the repository's own, of the gzipped files. The head of
// every file is fetched and has to say what the list says it is.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const _repository = 'TelegramMessenger/TinyASR';
const _host = 'https://huggingface.co';
const _output = 'lib/src/models/pinned_speech_models.dart';

/// The names the list gives to what is no recogniser.
const _helpers = {
  'silero-vad': 'detector',
  'tinylid': 'identifier',
  'tinypar': 'paragraphs',
};

Future<void> main(List<String> arguments) async {
  final client = HttpClient()..userAgent = null;
  try {
    final revision = arguments.firstOrNull ?? await _revision(client);
    final tree = await _json(
      client,
      '$_host/api/models/$_repository/tree/$revision/models',
    );
    final files = {
      for (final entry in (tree! as List).cast<Map<String, Object?>>())
        entry['path']! as String: entry,
    };
    final list = await _json(
      client,
      '$_host/$_repository/resolve/$revision/models.json',
    );
    final entries = <String>[];
    for (final entry in (list! as List).cast<Map<String, Object?>>()) {
      final languages = (entry['languages']! as List).cast<String>();
      final address = entry['model']! as String;
      final path = address.substring(address.indexOf('/models/') + 1);
      final lfs = files[path]?['lfs'] as Map<String, Object?>?;
      if (lfs == null) throw StateError('$path is not in the repository');
      final head = await _head(client, revision, path);
      final kind = _helpers[languages.first] ?? 'recogniser';
      _check(path, kind, languages, head);
      stdout.writeln(
        '$path: $kind, ${ascii.decode(head.sublist(0, 4), allowInvalid: true)}',
      );
      entries.add(
        _entry(
          id: path.split('/').last.split('.').first,
          kind: kind,
          languages: kind == 'recogniser' ? languages : const [],
          version: entry['version']! as int,
          size: lfs['size']! as int,
          sha256: lfs['oid']! as String,
          location: path,
        ),
      );
    }
    File(_output).writeAsStringSync(_library(revision, entries));
    final format = await Process.run('dart', ['format', _output]);
    if (format.exitCode != 0) throw StateError('${format.stderr}');
    stdout.writeln('${entries.length} files at $revision');
  } finally {
    client.close();
  }
}

Future<String> _revision(HttpClient client) async {
  final model = await _json(client, '$_host/api/models/$_repository');
  return (model! as Map<String, Object?>)['sha']! as String;
}

Future<Object?> _json(HttpClient client, String address) async =>
    jsonDecode(utf8.decode(await _bytes(client, address)));

/// The beginning of the file, unpacked as far as it goes.
Future<Uint8List> _head(HttpClient client, String revision, String path) async {
  final packed = await _bytes(
    client,
    '$_host/$_repository/resolve/$revision/$path',
    range: 'bytes=0-65535',
  );
  final head = BytesBuilder();
  // The rest of the file is missing, so a decoder that is closed would fail.
  final filter = RawZLibFilter.inflateFilter()
    ..process(packed, 0, packed.length);
  for (
    var piece = filter.processed(flush: false);
    piece != null;
    piece = filter.processed(flush: false)
  ) {
    head.add(piece);
  }
  return head.takeBytes();
}

Future<Uint8List> _bytes(
  HttpClient client,
  String address, {
  String? range,
}) async {
  final request = await client.getUrl(Uri.parse(address));
  if (range != null) request.headers.set(HttpHeaders.rangeHeader, range);
  final response = await request.close();
  if (response.statusCode != (range == null ? 200 : 206)) {
    throw HttpException('${response.statusCode}', uri: Uri.parse(address));
  }
  final bytes = BytesBuilder(copy: false);
  await response.forEach(bytes.add);
  return bytes.takeBytes();
}

void _check(String path, String kind, List<String> languages, Uint8List head) {
  final text = latin1.decode(head);
  final isRight = switch (kind) {
    'recogniser' => RegExp('^TZF[1-7]').hasMatch(text),
    'identifier' => text.startsWith('TLID'),
    'paragraphs' => text.startsWith('TPAR4'),
    _ => text.substring(0, 64).contains('silero'),
  };
  if (!isRight) throw StateError('$path is no $kind');
}

String _entry({
  required String id,
  required String kind,
  required List<String> languages,
  required int version,
  required int size,
  required String sha256,
  required String location,
}) {
  final tags = languages.map((tag) => "SpokenLanguage('$tag')").join(', ');
  return '''
SpeechModelFile(
  id: SpeechModelId('$id'),
  kind: SpeechModelKind.$kind,${tags.isEmpty ? '' : 'languages: [$tags],'}
  version: $version,
  size: $size,
  sha256: SpeechFileHash('$sha256'),
  location: '$location',
),''';
}

String _library(String revision, List<String> entries) =>
    '''
// Written by tool/pin_models.dart; do not edit.
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/models/speech_model_file.dart';

/// The models that are known without asking anybody: files of a public
/// repository at one revision, each with its size and hash.
abstract final class PinnedSpeechModels {
  /// The repository the files are in.
  static const String repository = '$_repository';

  /// The revision of it they are taken from.
  static const String revision = '$revision';

  /// The files.
  static const List<SpeechModelFile> files = [
${entries.join('\n')}
  ];
}
''';
