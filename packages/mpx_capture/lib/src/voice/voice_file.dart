import 'dart:typed_data';

/// The file a recording is written into, a piece at a time.
abstract interface class VoiceFile {
  /// Adds [bytes] at the end.
  Future<void> add(Uint8List bytes);

  /// Everything added so far.
  Future<Uint8List> read();

  /// Puts [bytes] in place of everything added.
  Future<void> replace(Uint8List bytes);

  /// Closes the file; its path, and its size in bytes.
  Future<({String path, int size})> finish();

  /// Drops the file. Harmless when it is gone.
  Future<void> delete();
}
