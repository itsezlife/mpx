import 'dart:js_interop';
import 'dart:typed_data';

import 'package:mpx_capture/src/voice/voice_file.dart';
import 'package:web/web.dart' as web;

/// Creates a file in memory; the path is only its name.
Future<VoiceFile> $createVoiceFile(String path) async => _WebVoiceFile();

/// The bytes behind the object URL [path].
Future<Uint8List> $readVoiceFile(String path) async {
  final response = await web.window.fetch(path.toJS).toDart;
  return (await response.arrayBuffer().toDart).toDart.asUint8List();
}

/// Frees the object URL [path].
Future<void> $deleteVoiceFile(String path) async =>
    web.URL.revokeObjectURL(path);

final class _WebVoiceFile implements VoiceFile {
  final BytesBuilder _bytes = BytesBuilder();
  String? _url;

  @override
  Future<void> add(Uint8List bytes) async => _bytes.add(bytes);

  @override
  Future<Uint8List> read() async => _bytes.toBytes();

  @override
  Future<void> replace(Uint8List bytes) async => _bytes
    ..clear()
    ..add(bytes);

  @override
  Future<({String path, int size})> finish() async {
    final size = _bytes.length;
    final blob = web.Blob(
      [_bytes.takeBytes().toJS].toJS,
      web.BlobPropertyBag(type: 'audio/ogg'),
    );
    return (path: _url = web.URL.createObjectURL(blob), size: size);
  }

  @override
  Future<void> delete() async {
    _bytes.clear();
    if (_url case final url?) web.URL.revokeObjectURL(url);
    _url = null;
  }
}
