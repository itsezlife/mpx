import 'dart:typed_data';

import 'package:mpx_core/src/speech/clip_file.dart';

/// The seam to the sound of a clip as samples: the sound track of a video, or
/// a sound file the platform reads and the bundled codec does not.
///
/// ## Contract
///
/// - [supports] answers at once and never changes: where it is false, [open]
///   fails with [ClipSoundFailed.unsupported].
/// - The work is done off the UI isolate.
/// - A sound is read in pieces, so that a long one is never whole in memory
///   where the platform allows it.
/// - The file is the caller's: it stays until the sound is closed, and is
///   released by whoever lent it.
///
/// `ClipSoundsContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class ClipSounds {
  /// Whether the sound of a file of [mimeType] can be read here.
  bool supports(String mimeType);

  /// Opens the first sound track of [file], at its start. Fails with a
  /// [ClipSoundFailed].
  Future<ClipSound> open(ClipFile file, {required String mimeType});
}

/// The sound of one clip, being read. Calls are served in the order they were
/// made.
abstract interface class ClipSound {
  /// Samples a second of one channel, as the file has them.
  int get sampleRate;

  /// How many channels the samples of [read] have, interleaved.
  int get channels;

  /// How long it is, where the file says so.
  Duration? get duration;

  /// The next samples of each channel, each -1 to 1: [count] of them at most
  /// and one at least. None only at the end. Fails with a [ClipSoundFailed].
  Future<Float32List> read(int count);

  /// Lets it go. Does nothing when it is closed; [read] then throws a
  /// [StateError].
  Future<void> close();
}

/// The sound of a clip could not be read.
final class ClipSoundFailed implements Exception {
  /// Creates the failure.
  const ClipSoundFailed(this.code, {this.cause});

  /// The [code] where the platform reads no such file.
  static const String unsupported = 'unsupported';

  /// The [code] of a file without a sound track.
  static const String noSound = 'noSound';

  /// The [code] of a file that cannot be read.
  static const String unreadable = 'unreadable';

  /// A short, stable reason free of user content: one of the constants here,
  /// or the implementation's own.
  final String code;

  /// The underlying error, for logs.
  final Object? cause;

  @override
  String toString() => 'ClipSoundFailed($code)';
}
