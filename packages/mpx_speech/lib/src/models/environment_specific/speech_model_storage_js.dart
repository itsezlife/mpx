import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:mpx_speech/src/models/speech_model_file.dart';
import 'package:mpx_speech/src/models/speech_model_storage.dart';
import 'package:web/web.dart' as web;

/// The storage in the cache [place].
SpeechModelStorage $openSpeechModelStorage(String place) =>
    SpeechModelStorage$JS(place);

/// A cache of the browser's Cache Storage, shared by every tab of the origin.
///
/// A part is kept in pieces, each an entry named by the bytes it has, since an
/// entry cannot be added to. A record is written after its file and deleted
/// before it.
final class SpeechModelStorage$JS implements SpeechModelStorage {
  /// Keeps models in the cache called [name].
  SpeechModelStorage$JS(this.name);

  /// The name of the cache.
  final String name;

  /// No request goes there: an entry of a cache has to have an address.
  static const String _root = 'https://mpx-speech.invalid/';
  static const String _choices = '${_root}choices';

  static String _modelOf(SpeechFileHash sha256) => '$_root$sha256/model';
  static String _recordOf(SpeechFileHash sha256) => '$_root$sha256/record';

  web.Cache? _cache;

  Future<web.Cache> _opened() async =>
      _cache ??= await web.window.caches.open(name).toDart;

  @override
  Future<SpeechStorageContents> open() async {
    // A page that is not secure has neither.
    if (!web.window.has('caches') || !web.window.navigator.has('locks')) {
      throw UnsupportedError('This page has no Cache Storage');
    }
    final cache = await _opened();
    final entries = await _entries(cache);
    final records = <SpeechFileHash, String>{};
    final parts = <SpeechFileHash, int>{};
    for (final MapEntry(key: sha256, value: names) in entries.entries) {
      if (names.contains('record') && names.contains('model')) {
        if (await _text(cache, _recordOf(sha256)) case final record?) {
          records[sha256] = record;
        }
      } else {
        final pieces = _pieces(names);
        if (pieces.isNotEmpty) parts[sha256] = pieces.last.end;
        // Unless another tab is landing it now.
        if (names.contains('model') || names.contains('record')) {
          await _whenFree(sha256, () async {
            if (await holds(sha256)) return;
            await cache.delete(_recordOf(sha256).toJS).toDart;
            await cache.delete(_modelOf(sha256).toJS).toDart;
          });
        }
      }
    }
    return SpeechStorageContents(
      records: records,
      parts: parts,
      choices: await _text(cache, _choices),
    );
  }

  @override
  Future<SpeechModelPart> part(SpeechFileHash sha256) async {
    final cache = await _opened();
    final pieces = _pieces((await _entries(cache))[sha256] ?? const {});
    return _Part(cache, sha256, pieces.isEmpty ? 0 : pieces.last.end);
  }

  @override
  Future<void> land(SpeechModelFile file, {required String record}) async {
    final cache = await _opened();
    final sha256 = file.sha256;
    final packed = await _whole(cache, sha256);
    final hash = await web.window.crypto.subtle
        .digest('SHA-256'.toJS, packed.toJS)
        .toDart;
    if (_hex((hash! as JSArrayBuffer).toDart.asUint8List()) != sha256) {
      throw const SpeechModelBroken();
    }
    final body = switch (packed) {
      [0x1f, 0x8b, ...] => await _unpacked(packed),
      _ => packed,
    };
    await _put(cache, _modelOf(sha256), body.toJS);
    await _put(cache, _recordOf(sha256), record.toJS);
    await _removePieces(cache, sha256);
  }

  @override
  Future<bool> holds(SpeechFileHash sha256) async {
    final cache = await _opened();
    final record = await cache.match(_recordOf(sha256).toJS).toDart;
    final model = await cache.match(_modelOf(sha256).toJS).toDart;
    return record != null && model != null;
  }

  @override
  SpeechModelData dataOf(SpeechFileHash sha256) => SpeechModelData(
    sha256: sha256,
    read: () async {
      final cache = await _opened();
      final model = await cache.match(_modelOf(sha256).toJS).toDart;
      if (model == null) throw StateError('The model was deleted');
      return (await model.arrayBuffer().toDart).toDart.asUint8List();
    },
  );

  @override
  Future<void> remove(SpeechFileHash sha256) async {
    final cache = await _opened();
    await cache.delete(_recordOf(sha256).toJS).toDart;
    await cache.delete(_modelOf(sha256).toJS).toDart;
    await _removePieces(cache, sha256);
  }

  @override
  Future<void> keepChoices(String choices) async =>
      _put(await _opened(), _choices, choices.toJS);

  @override
  Future<T> alone<T>(SpeechFileHash sha256, Future<T> Function() work) {
    // What the work gives goes past the lock: an error that went through it
    // would come back in a box of the browser's.
    final done = Completer<T>();
    Future<void> run() async {
      try {
        done.complete(await work());
      } on Object catch (error, stackTrace) {
        done.completeError(error, stackTrace);
      }
    }

    web.window.navigator.locks
        .request(
          _lockOf(sha256),
          ((web.Lock? _) => run().then(_done).toJS).toJS,
        )
        .toDart
        .then<void>((_) {}, onError: done.completeError);
    return done.future;
  }

  Future<void> _whenFree(SpeechFileHash sha256, Future<void> Function() work) =>
      web.window.navigator.locks
          .request(
            _lockOf(sha256),
            web.LockOptions(ifAvailable: true),
            ((web.Lock? lock) => (lock == null ? Future<void>.value() : work())
                    .then(_done)
                    .toJS)
                .toJS,
          )
          .toDart;

  static JSAny? _done(Object? _) => null;

  String _lockOf(SpeechFileHash sha256) => 'mpx-speech/$name/$sha256';

  /// What there is of every file, by its hash.
  Future<Map<SpeechFileHash, Set<String>>> _entries(web.Cache cache) async {
    final entries = <SpeechFileHash, Set<String>>{};
    for (final request in (await cache.keys().toDart).toDart) {
      final names = request.url.substring(_root.length).split('/');
      if (names.length < 2) continue;
      (entries[SpeechFileHash(names.first)] ??= {}).add(
        names.skip(1).join('/'),
      );
    }
    return entries;
  }

  /// The pieces that follow each other from the first byte on.
  static List<({String name, int start, int end})> _pieces(Set<String> names) {
    final all = [
      for (final name in names)
        if (name.split('/') case ['part', final range])
          if (range.split('-') case [final start, final end])
            (name: name, start: int.parse(start), end: int.parse(end)),
    ]..sort((a, b) => a.start.compareTo(b.start));
    var end = 0;
    return [
      for (final piece in all)
        if (piece.start == end && (end = piece.end) > 0) piece,
    ];
  }

  Future<Uint8List> _whole(web.Cache cache, SpeechFileHash sha256) async {
    final pieces = _pieces((await _entries(cache))[sha256] ?? const {});
    final whole = Uint8List(pieces.isEmpty ? 0 : pieces.last.end);
    for (final piece in pieces) {
      final entry = await cache
          .match('$_root$sha256/${piece.name}'.toJS)
          .toDart;
      if (entry == null) throw const SpeechModelBroken();
      final bytes = (await entry.arrayBuffer().toDart).toDart.asUint8List();
      whole.setAll(piece.start, bytes);
    }
    return whole;
  }

  Future<void> _removePieces(web.Cache cache, SpeechFileHash sha256) async {
    for (final name in (await _entries(cache))[sha256] ?? const <String>{}) {
      if (!name.startsWith('part/')) continue;
      await cache.delete('$_root$sha256/$name'.toJS).toDart;
    }
  }

  static Future<Uint8List> _unpacked(Uint8List packed) async {
    try {
      final unpacking = web.DecompressionStream('gzip');
      final stream = web.Blob([packed.toJS].toJS).stream().pipeThrough(
        web.ReadableWritablePair(
          readable: unpacking.readable,
          writable: unpacking.writable,
        ),
      );
      final bytes = await web.Response(stream).arrayBuffer().toDart;
      return bytes.toDart.asUint8List();
    } on Object {
      throw const SpeechModelBroken();
    }
  }

  static Future<void> _put(web.Cache cache, String address, JSAny body) =>
      cache.put(address.toJS, web.Response(body)).toDart;

  static Future<String?> _text(web.Cache cache, String address) async {
    final entry = await cache.match(address.toJS).toDart;
    return entry == null ? null : (await entry.text().toDart).toDart;
  }

  static String _hex(Uint8List bytes) =>
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
}

/// A part in pieces. A piece is kept when it is big enough, so that a page that
/// goes away loses little, and the rest at the end.
final class _Part implements SpeechModelPart {
  _Part(this._cache, this._sha256, this.length) : _kept = length;

  static const int _pieceLength = 1 << 20;

  final web.Cache _cache;
  final SpeechFileHash _sha256;
  final BytesBuilder _waiting = BytesBuilder();
  int _kept;

  @override
  int length;

  @override
  Future<void> add(List<int> bytes) async {
    _waiting.add(bytes);
    length += bytes.length;
    if (_waiting.length >= _pieceLength) await _keep();
  }

  @override
  Future<void> close() => _keep();

  Future<void> _keep() async {
    if (_waiting.isEmpty) return;
    final piece = _waiting.takeBytes();
    final end = _kept + piece.length;
    await SpeechModelStorage$JS._put(
      _cache,
      '${SpeechModelStorage$JS._root}$_sha256/part/$_kept-$end',
      piece.toJS,
    );
    _kept = end;
  }
}
