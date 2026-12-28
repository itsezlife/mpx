import 'dart:typed_data';

import 'package:mpx_core/src/audio/native_sound_file.dart';
import 'package:mpx_core/src/audio/testing/native_sound_calls_js.dart'
    if (dart.library.ffi) 'package:mpx_core/src/audio/testing/native_sound_calls_vm.dart'
    as environment_specific;

/// A file whose bytes come when a test says so, in any order, or never: the
/// [NativeSoundBytes] of a file on its way.
///
/// It is read on the isolate that made it only, so by a file a test reads
/// itself ([CalledSoundFile]) and not by a player. Not on the web.
abstract interface class ArrivingSoundBytes {
  /// Creates the bytes of [file], none of them there yet.
  factory ArrivingSoundBytes(Uint8List file) =>
      environment_specific.$createArrivingSoundBytes(file);

  /// What a codec is handed.
  NativeSoundBytes get bytes;

  /// The offsets that were read before their byte was there, in order.
  List<int> get missed;

  /// How many bytes were read.
  int get read;

  /// What a missing byte is answered with: [NativeSoundBytes.waits], or a
  /// failure.
  abstract int answer;

  /// Whether they were released.
  bool get isClosed;

  /// The bytes from [start] up to [end] are there from now on.
  void land(int start, [int? end]);

  /// Frees what the test made. Nothing reads them after.
  void dispose();
}

/// A [NativeSoundFile] called through its addresses, as a player calls it. Not
/// on the web.
abstract interface class CalledSoundFile {
  /// Calls [file], which is this one's from now on.
  factory CalledSoundFile(NativeSoundFile file) =>
      environment_specific.$callSoundFile(file);

  /// The file.
  NativeSoundFile get file;

  /// The next samples, up to [count] of each channel; null while it waits for
  /// bytes. A [StateError] when it cannot be read.
  Float32List? read(int count);

  /// Goes to [position]; what the file answered.
  int seek(int position);

  /// Everything from here to the end. Nothing may be missing.
  Float32List readAll();

  /// Releases the file.
  void close();
}
