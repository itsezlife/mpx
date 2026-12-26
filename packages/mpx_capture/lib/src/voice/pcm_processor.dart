import 'dart:typed_data';

/// The place between the microphone and the encoder: noise suppression, gain
/// or whatever a host puts there. None is built in.
///
/// One is made for each recording. One that throws is dropped, and the
/// recording goes on with the sound as it comes.
abstract interface class PcmProcessor {
  /// Takes the next [block] and gives the sound to record. It may hold some
  /// back to work on frames of its own length.
  Float32List process(Float32List block);

  /// The sound still held back, at the end of the recording. Nothing is asked
  /// after.
  Float32List finish();
}
