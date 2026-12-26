import 'dart:typed_data';

import 'package:meta/meta.dart';

/// The seam between a codec and a player whose sound is made off Dart: opens
/// a file so that native code reads its samples itself, on its own thread.
///
/// A codec package implements it beside its Dart interface; a host hands it to
/// the player it builds, so neither package knows the other.
abstract interface class NativeSoundFiles {
  /// Opens [file] at its start, on the calling isolate: a voice of minutes
  /// takes a moment.
  ///
  /// The bytes are copied. Fails as the codec's own reading does, on the web
  /// always: there is no native code to read it.
  NativeSoundFile openNative(Uint8List file);
}

/// An open file, as the addresses of native functions.
///
/// It belongs to whoever is handed it, who calls [close] once. Its functions
/// are called by one thread at a time, any thread, and with [user] first:
///
/// ```c
/// // Reads the next `count` samples of each channel, interleaved floats of -1
/// // to 1 at 48 kHz, and gives how many there were: fewer only at the end,
/// // none past it, negative when it cannot be read.
/// int64_t read(void* user, float* samples, int64_t count);
/// // Goes to a sample, 0 to the length. 0, or negative when it cannot.
/// int32_t seek(void* user, int64_t position);
/// void close(void* user);
/// ```
@immutable
final class NativeSoundFile {
  /// Creates the description of an open file.
  const NativeSoundFile({
    required this.user,
    required this.read,
    required this.seek,
    required this.close,
    required this.channels,
    required this.length,
  }) : assert(channels == 1 || channels == 2, 'one or two channels');

  /// The first argument of each function.
  final int user;

  /// The address of the reading function.
  final int read;

  /// The address of the seeking function.
  final int seek;

  /// The address of the function that releases the file.
  final int close;

  /// How many values a sample has, 1 or 2.
  final int channels;

  /// How many samples of one channel it is long.
  final int length;
}
