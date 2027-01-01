import 'dart:typed_data';

import 'package:meta/meta.dart';

/// Where a model is: the unpacked file, not the `.gz` it is published as.
///
/// The library checks a file as it loads it, and a damaged one is refused. One
/// made to harm is not its concern: load files whose hash you know.
@immutable
sealed class TinyasrModelData {
  const TinyasrModelData();

  /// A file of the device. The library reads it piece by piece, so this takes
  /// less memory than [TinyasrModelData.bytes].
  ///
  /// A page has no files: there `TinyasrRecognizer` takes the `blob:` address
  /// of a `Blob` instead, and `TinyasrLibrary` only bytes.
  const factory TinyasrModelData.file(String path) = TinyasrModelFile;

  /// The bytes of a file. They are copied, and not needed after the call.
  const factory TinyasrModelData.bytes(Uint8List bytes) = TinyasrModelBytes;
}

/// See [TinyasrModelData.file].
final class TinyasrModelFile extends TinyasrModelData {
  /// Creates it for the file at [path].
  const TinyasrModelFile(this.path);

  /// Where the file is.
  final String path;

  @override
  String toString() => 'TinyasrModelData.file($path)';
}

/// See [TinyasrModelData.bytes].
final class TinyasrModelBytes extends TinyasrModelData {
  /// Creates it from [bytes].
  const TinyasrModelBytes(this.bytes);

  /// The file's bytes.
  final Uint8List bytes;

  @override
  String toString() => 'TinyasrModelData.bytes(${bytes.length})';
}

/// Bytes that are in the library's memory already. Who put them there releases
/// them after the load.
@internal
final class TinyasrModelMemory extends TinyasrModelData {
  /// Creates it for [size] bytes at [address].
  const TinyasrModelMemory(this.address, this.size);

  /// Where they are.
  final int address;

  /// How many there are.
  final int size;
}
