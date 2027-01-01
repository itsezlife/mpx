import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/models/speech_model_file.dart';
import 'package:mpx_speech/src/models/speech_model_source.dart';

/// A [SpeechModelSource] without a network: a test lets bytes arrive.
final class FakeSpeechModelSource implements SpeechModelSource {
  /// Offers [files]; [sample] when none are given.
  FakeSpeechModelSource([List<SpeechModelFile>? files])
    : files = files ?? sample;

  /// A detector, an identifier, a model of two languages and one of a language
  /// with two ways to be written.
  static List<SpeechModelFile> get sample => [
    file('detector', kind: SpeechModelKind.detector, size: 40),
    file('identifier', kind: SpeechModelKind.identifier, size: 60),
    file('shared', languages: const ['en', 'de'], size: 1000),
    file('own', languages: const ['uz-Latn', 'uz-Cyrl'], size: 500),
  ];

  /// An entry whose bytes this source has. Another [revision] has other bytes.
  static SpeechModelFile file(
    String id, {
    SpeechModelKind kind = SpeechModelKind.recogniser,
    List<String> languages = const [],
    int size = 100,
    int version = 1,
    int revision = 1,
  }) => SpeechModelFile.checked(
    id: SpeechModelId(id),
    kind: kind,
    languages: [for (final tag in languages) SpokenLanguage(tag)],
    version: version,
    size: size,
    sha256: sha256.convert(_bytes(id, revision, size)).toString(),
    location: '$id/$revision',
  );

  /// What [models] gives; null makes it fail.
  List<SpeechModelFile>? files;

  /// How often [models] was asked.
  int asked = 0;

  /// Every [read], as the file's id and the offset.
  final List<({String id, int offset})> reads = [];

  /// Files whose bytes are not what their hash says, by id.
  final Set<String> broken = {};

  final List<_Transfer> _transfers = [];

  /// The ids of the files that are being read now.
  List<String> get reading => [for (final t in _transfers) t.file.id];

  /// Lets [bytes] more of everything that is read now arrive, or the rest; or
  /// only of the file [id].
  void arrive([int? bytes, String? id]) {
    for (final transfer in [..._transfers]) {
      if (id != null && transfer.file.id != id) continue;
      final left = transfer.file.size - transfer.position;
      final count = bytes == null || bytes > left ? left : bytes;
      final whole = broken.contains(transfer.file.id)
          ? Uint8List(transfer.file.size)
          : bytesOf(transfer.file);
      final end = transfer.position + count;
      transfer.controller.add(whole.sublist(transfer.position, end));
      transfer.position = end;
      if (end == transfer.file.size) _end(transfer);
    }
  }

  /// Breaks everything that is read now, or only the file [id].
  void fail([String? id]) {
    for (final transfer in [..._transfers]) {
      if (id != null && transfer.file.id != id) continue;
      transfer.controller.addError(const FakeSourceGone());
      _end(transfer);
    }
  }

  /// The bytes of [file].
  static Uint8List bytesOf(SpeechModelFile file) {
    final [id, revision] = file.location.split('/');
    return _bytes(id, int.parse(revision), file.size);
  }

  @override
  Future<List<SpeechModelFile>> models() async {
    asked++;
    return files ?? (throw const FakeSourceGone());
  }

  @override
  Stream<List<int>> read(SpeechModelFile file, {int offset = 0}) {
    reads.add((id: file.id, offset: offset));
    late final _Transfer transfer;
    // Closed when the transfer ends.
    // ignore: close_sinks
    final controller = StreamController<List<int>>(
      onListen: () => _transfers.add(transfer),
      onCancel: () => _transfers.remove(transfer),
    );
    transfer = _Transfer(file, controller, offset);
    return controller.stream;
  }

  void _end(_Transfer transfer) {
    _transfers.remove(transfer);
    unawaited(transfer.controller.close());
  }

  static Uint8List _bytes(String id, int revision, int size) {
    final seed = id.codeUnits.fold(revision * 31, (sum, unit) => sum + unit);
    return Uint8List.fromList([
      for (var i = 0; i < size; i++) (seed + i * 7) & 0xff,
    ]);
  }
}

/// What a [FakeSpeechModelSource] fails with.
final class FakeSourceGone implements Exception {
  /// Creates the failure.
  const FakeSourceGone();
}

final class _Transfer {
  _Transfer(this.file, this.controller, this.position);

  final SpeechModelFile file;
  final StreamController<List<int>> controller;
  int position;
}
