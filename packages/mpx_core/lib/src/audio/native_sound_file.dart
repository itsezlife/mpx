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

/// A codec that also reads files which are still on their way; one that is no
/// such codec is given files whole.
abstract interface class NativeSoundStreams implements NativeSoundFiles {
  /// Opens a file at its start of which not all may be there yet, or answers
  /// null while what its opening reads is not: [bytes] knows by then what that
  /// is, and the same call is made again once it came.
  ///
  /// [bytes] belongs to the file from the moment one is given; until then, and
  /// where this fails, to the caller. Fails as [openNative] does, and also when
  /// the bytes cannot be read.
  NativeSoundFile? openStreamed(NativeSoundBytes bytes);
}

/// The bytes of a file that may still be on its way, as the addresses of native
/// functions: what a codec reads a [NativeSoundFile] from without holding all
/// of it.
///
/// Nothing here waits. What is not there is asked for by whoever made this, who
/// has what waits for it tried again. Its functions are called by one thread at
/// a time, any thread, and with [user] first:
///
/// ```c
/// // Writes the bytes from `offset` on, up to `count` of them, 1 at least, and
/// // gives how many: fewer where only those are there. 0 at the end,
/// // NativeSoundBytes.waits when the first is not there yet, any other
/// // negative number when it cannot be read.
/// int64_t read(void* user, int64_t offset, uint8_t* bytes, int64_t count);
/// void close(void* user);
/// ```
@immutable
final class NativeSoundBytes {
  /// Creates the description of a file's bytes.
  const NativeSoundBytes({
    required this.user,
    required this.read,
    required this.close,
    required this.length,
  });

  /// What a native function answers when bytes it needs are not there yet: the
  /// same call is made again later. No codec uses the number for a failure.
  static const int waits = -100;

  /// The first argument of each function.
  final int user;

  /// The address of the reading function.
  final int read;

  /// The address of the function that releases the bytes.
  final int close;

  /// How many bytes the file is long.
  final int length;
}

/// An open file, as the addresses of native functions.
///
/// It belongs to whoever is handed it, who calls [close] once. Its functions
/// are called by one thread at a time, any thread, and with [user] first:
///
/// ```c
/// // Reads the next `count` samples of each channel, interleaved floats of -1
/// // to 1 at 48 kHz, and gives how many there were: fewer only at the end and
/// // where the next bytes are not there yet, none past the end, negative when it
/// // cannot be read.
/// int64_t read(void* user, float* samples, int64_t count);
/// // Goes to a sample, 0 to the length. 0, or negative when it cannot.
/// int32_t seek(void* user, int64_t position);
/// void close(void* user);
/// ```
///
/// One of [NativeSoundStreams.openStreamed] gives [NativeSoundBytes.waits] where
/// it needs bytes that are not there yet, and does not wait itself. The same
/// call made again goes on from there; a seek that waits has to be made again,
/// or another one, before the next reading.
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
