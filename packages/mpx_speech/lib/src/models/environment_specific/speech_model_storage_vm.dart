import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:mpx_speech/src/models/speech_model_file.dart';
import 'package:mpx_speech/src/models/speech_model_storage.dart';
import 'package:path/path.dart' as p;

/// The storage in the directory [place].
SpeechModelStorage $openSpeechModelStorage(String place) =>
    SpeechModelStorage$VM(place);

/// A directory with `<sha256>.part`, `<sha256>.model` and `<sha256>.json`
/// files. Everything that changes at once is written under `.new` and renamed.
///
/// A record is written after its file and deleted before it, so a file without
/// a record is one whose landing or deletion was cut short.
final class SpeechModelStorage$VM implements SpeechModelStorage {
  /// Keeps models in the directory [path].
  SpeechModelStorage$VM(this.path);

  /// The directory.
  final String path;

  static const String _choices = 'choices.json';

  /// The only names that are ever deleted.
  static final RegExp _ownName = RegExp(
    r'^([0-9a-f]{64})\.(part|model|json)(\.new)?$|^choices\.json\.new$',
  );

  String _partOf(SpeechFileHash sha256) => p.join(path, '$sha256.part');
  String _modelOf(SpeechFileHash sha256) => p.join(path, '$sha256.model');
  String _recordOf(SpeechFileHash sha256) => p.join(path, '$sha256.json');

  @override
  Future<SpeechStorageContents> open() async {
    final directory = await Directory(path).create(recursive: true);
    final files = <String, File>{};
    await for (final entity in directory.list(followLinks: false)) {
      final name = p.basename(entity.path);
      if (entity is! File) continue;
      if (_ownName.firstMatch(name) case final match?) {
        if (match.group(3) != null || match.group(1) == null) {
          await _delete(entity.path);
        } else {
          files[name] = entity;
        }
      }
    }
    final records = <SpeechFileHash, String>{};
    final parts = <SpeechFileHash, int>{};
    for (final MapEntry(key: name, value: file) in files.entries) {
      final sha256 = SpeechFileHash(p.basenameWithoutExtension(name));
      switch (p.extension(name)) {
        case '.json' when files.containsKey('$sha256.model'):
          records[sha256] = await file.readAsString();
        case '.model' when files.containsKey('$sha256.json'):
          break;
        case '.part' when !files.containsKey('$sha256.json'):
          parts[sha256] = await file.length();
        default:
          await _delete(file.path);
      }
    }
    final choices = File(p.join(path, _choices));
    return SpeechStorageContents(
      records: records,
      parts: parts,
      choices: choices.existsSync() ? await choices.readAsString() : null,
    );
  }

  @override
  Future<SpeechModelPart> part(SpeechFileHash sha256) async {
    final file = await File(_partOf(sha256)).open(mode: FileMode.append);
    return _Part(file, await file.length());
  }

  @override
  Future<void> land(SpeechModelFile file, {required String record}) {
    final from = _partOf(file.sha256);
    final to = _modelOf(file.sha256);
    final recordPath = _recordOf(file.sha256);
    final sha256 = file.sha256;
    return Isolate.run(() => _land(from, to, sha256, recordPath, record));
  }

  @override
  Future<bool> holds(SpeechFileHash sha256) async =>
      File(_recordOf(sha256)).existsSync() &&
      File(_modelOf(sha256)).existsSync();

  @override
  SpeechModelData dataOf(SpeechFileHash sha256) {
    final model = _modelOf(sha256);
    return SpeechModelData(
      sha256: sha256,
      path: model,
      read: () => File(model).readAsBytes(),
    );
  }

  @override
  Future<void> remove(SpeechFileHash sha256) async {
    await _delete(_recordOf(sha256));
    await _delete(_partOf(sha256));
    await _delete(_modelOf(sha256));
  }

  @override
  Future<void> keepChoices(String choices) =>
      _replace(p.join(path, _choices), choices);

  @override
  Future<T> alone<T>(SpeechFileHash sha256, Future<T> Function() work) =>
      work();

  static Future<void> _land(
    String from,
    String to,
    String expected,
    String recordPath,
    String record,
  ) async {
    final part = File(from);
    final hash = await sha256.bind(part.openRead()).first;
    if (hash.toString() != expected) throw const SpeechModelBroken();
    final magic = await part.openRead(0, 2).expand((bytes) => bytes).toList();
    final isPacked = listEquals(magic, const [0x1f, 0x8b]);
    final unpacked = File('$to.new');
    final sink = unpacked.openWrite();
    try {
      await sink.addStream(
        isPacked ? gzip.decoder.bind(part.openRead()) : part.openRead(),
      );
      await sink.flush();
      await sink.close();
    } on Object catch (error) {
      await sink.close().then((_) {}, onError: (Object _) {});
      await _delete(unpacked.path);
      if (error is FormatException) throw const SpeechModelBroken();
      rethrow;
    }
    await unpacked.rename(to);
    await _replace(recordPath, record);
    await _delete(from);
  }

  static Future<void> _replace(String path, String text) async {
    final written = await File('$path.new').writeAsString(text, flush: true);
    await written.rename(path);
  }

  static Future<void> _delete(String path) async {
    try {
      await File(path).delete();
    } on PathNotFoundException {
      // It is gone already.
    } on FileSystemException {
      // Windows keeps a file that an engine has open. Without its record it
      // is deleted by the next open.
      if (!Platform.isWindows) rethrow;
    }
  }
}

final class _Part implements SpeechModelPart {
  _Part(this._file, this.length);

  final RandomAccessFile _file;

  @override
  int length;

  @override
  Future<void> add(List<int> bytes) async {
    await _file.writeFrom(bytes);
    length += bytes.length;
  }

  @override
  Future<void> close() async {
    try {
      await _file.flush();
    } finally {
      await _file.close();
    }
  }
}
