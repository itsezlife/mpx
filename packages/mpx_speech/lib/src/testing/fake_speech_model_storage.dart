import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:mpx_speech/src/models/speech_model_file.dart';
import 'package:mpx_speech/src/models/speech_model_storage.dart';

/// A [SpeechModelStorage] in memory. It checks the hash and unpacks nothing.
final class FakeSpeechModelStorage implements SpeechModelStorage {
  final Map<SpeechFileHash, Uint8List> _models = {};
  final Map<SpeechFileHash, String> _records = {};
  final Map<SpeechFileHash, Uint8List> _parts = {};
  String? _choices;

  /// Fails the next calls that would write, as a full disk does.
  bool isFull = false;

  /// Fails [open], as a page that may keep nothing does.
  bool isMissing = false;

  /// The files that are here, by their SHA-256.
  Iterable<String> get files => _models.keys;

  /// The files that are here in part, by their SHA-256.
  Iterable<String> get parts => _parts.keys;

  @override
  Future<SpeechStorageContents> open() async {
    if (isMissing) throw UnsupportedError('Nothing can be kept here');
    return SpeechStorageContents(
      records: {..._records},
      parts: _parts.map((sha256, part) => MapEntry(sha256, part.length)),
      choices: _choices,
    );
  }

  @override
  Future<SpeechModelPart> part(SpeechFileHash sha256) async =>
      _Part(this, sha256);

  @override
  Future<void> land(SpeechModelFile file, {required String record}) async {
    _write();
    final part = _parts[file.sha256] ?? Uint8List(0);
    if (sha256.convert(part).toString() != file.sha256) {
      throw const SpeechModelBroken();
    }
    _models[file.sha256] = part;
    _records[file.sha256] = record;
    _parts.remove(file.sha256);
  }

  @override
  Future<bool> holds(SpeechFileHash sha256) async =>
      _models.containsKey(sha256);

  @override
  SpeechModelData dataOf(SpeechFileHash sha256) => SpeechModelData(
    sha256: sha256,
    read: () async =>
        _models[sha256] ?? (throw StateError('The model was deleted')),
  );

  @override
  Future<void> remove(SpeechFileHash sha256) async {
    _models.remove(sha256);
    _records.remove(sha256);
    _parts.remove(sha256);
  }

  @override
  Future<void> keepChoices(String choices) async {
    _write();
    _choices = choices;
  }

  @override
  Future<T> alone<T>(SpeechFileHash sha256, Future<T> Function() work) =>
      work();

  void _write() {
    if (isFull) throw const FakeStorageFull();
  }
}

/// What a [FakeSpeechModelStorage] without space fails with.
@immutable
final class FakeStorageFull implements Exception {
  /// Creates the failure.
  const FakeStorageFull();
}

final class _Part implements SpeechModelPart {
  _Part(this._storage, this._sha256);

  final FakeSpeechModelStorage _storage;
  final SpeechFileHash _sha256;

  Uint8List get _bytes => _storage._parts[_sha256] ?? Uint8List(0);

  @override
  int get length => _bytes.length;

  @override
  Future<void> add(List<int> bytes) async {
    _storage._write();
    _storage._parts[_sha256] = Uint8List.fromList([..._bytes, ...bytes]);
  }

  @override
  Future<void> close() async {}
}
