import 'dart:io';
import 'dart:typed_data';

import 'package:mpx_capture/src/voice/voice_file.dart';

/// Creates the file at [path], in place of one that is there.
Future<VoiceFile> $createVoiceFile(String path) async =>
    _IoVoiceFile(File(path), await File(path).open(mode: FileMode.write));

/// The bytes of the finished file at [path].
Future<Uint8List> $readVoiceFile(String path) => File(path).readAsBytes();

/// Deletes the finished file at [path], of a take of any kind; nothing when it
/// is gone.
Future<void> $deleteTakeFile(String path) async {
  try {
    await File(path).delete();
  } on PathNotFoundException {
    // Gone already.
  }
}

final class _IoVoiceFile implements VoiceFile {
  _IoVoiceFile(this._file, this._open);

  final File _file;
  final RandomAccessFile _open;
  bool _isClosed = false;

  @override
  Future<void> add(Uint8List bytes) => _open.writeFrom(bytes);

  @override
  Future<Uint8List> read() => _file.readAsBytes();

  @override
  Future<void> replace(Uint8List bytes) async {
    await _open.setPosition(0);
    await _open.truncate(0);
    await _open.writeFrom(bytes);
  }

  @override
  Future<({String path, int size})> finish() async {
    final size = await _open.length();
    await _close();
    return (path: _file.path, size: size);
  }

  @override
  Future<void> delete() async {
    await _close();
    await $deleteTakeFile(_file.path);
  }

  Future<void> _close() async {
    if (_isClosed) return;
    _isClosed = true;
    await _open.close();
  }
}
