import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/edit/frame_loop.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/pipeline/cancellation_token.dart';

/// The file format of an encoded animation.
enum AnimationFormat {
  /// WebM: VP9 with transparency, without sound.
  webm('webm');

  const AnimationFormat(this.extension);

  /// What the name of such a file ends with.
  final String extension;
}

/// The seam through which rendered frames become an animated file with
/// transparency, such as a video sticker.
///
/// Optional everywhere: few platforms have an encoder for it, and one that
/// brings its own library is only there when the app asked for it. Ask
/// [isAvailable] before drawing the frames; without an encoder a caller makes
/// a still.
///
/// `AnimationEncoderContract` (in `testing.dart`) holds every implementation
/// to this.
abstract interface class AnimationEncoder {
  /// Whether it can encode here. It never changes.
  bool get isAvailable;

  /// Encodes the frame loop in the file [loopPath] (see [FrameLoop]) as
  /// [AnimationSpec] says, off the UI isolate, at the size of its frames.
  ///
  /// Frame `i` of the result is the loop's frame at `i / frameRate` seconds
  /// ([FrameLoop.frameAt]), so a loop shorter than the result plays again, and
  /// one with another frame rate keeps its speed.
  ///
  /// The file at [outputPath], in a directory that must exist, replaces what is
  /// there and is whole from the moment it has its name. It is never larger
  /// than [AnimationSpec.maxBytes]: what gives way is the quality, in a few
  /// attempts at most.
  ///
  /// [onProgress] is called with a growing fraction, 1 at the end. Cancelling
  /// [cancellation] ends it within a few frames.
  ///
  /// Fails with an [AnimationEncodeFailed]; it has made no file then.
  Future<EncodedAnimation> encodeAnimation(
    String loopPath, {
    required AnimationSpec spec,
    required String outputPath,
    ValueChanged<double>? onProgress,
    CancellationToken? cancellation,
  });
}

/// How long an animation is, how it plays and how large its file may be.
@immutable
final class AnimationSpec {
  /// Creates the spec.
  const AnimationSpec({
    required this.duration,
    this.frameRate = 30,
    this.maxBytes,
  }) : assert(frameRate > 0 && frameRate <= FrameLoop.maxRate, 'frameRate'),
       assert(maxBytes == null || maxBytes > 0, 'maxBytes must be positive.');

  /// How long it is; it ends with the last frame begun within this time.
  final Duration duration;

  /// Frames a second.
  final int frameRate;

  /// The most bytes the file may have; null for no limit.
  final int? maxBytes;

  /// How many frames there are, one at least.
  int get length {
    final frames =
        (duration.inMicroseconds * frameRate - 1) ~/
            Duration.microsecondsPerSecond +
        1;
    return frames < 1 ? 1 : frames;
  }

  /// When frame [index] is shown.
  Duration timeOf(int index) => Duration(
    microseconds: index * Duration.microsecondsPerSecond ~/ frameRate,
  );

  @override
  bool operator ==(Object other) =>
      other is AnimationSpec &&
      other.duration == duration &&
      other.frameRate == frameRate &&
      other.maxBytes == maxBytes;

  @override
  int get hashCode => Object.hash(duration, frameRate, maxBytes);

  @override
  String toString() =>
      'AnimationSpec($duration at $frameRate, $maxBytes bytes at most)';
}

/// An animation an [AnimationEncoder] wrote.
@immutable
final class EncodedAnimation {
  /// Describes the animation.
  const EncodedAnimation({
    required this.format,
    required this.size,
    required this.duration,
    required this.frameRate,
    required this.byteSize,
  });

  /// The format it is in.
  final AnimationFormat format;

  /// Its size in pixels.
  final MediaDimensions size;

  /// How long it is.
  final Duration duration;

  /// Frames a second.
  final int frameRate;

  /// Its size in bytes.
  final int byteSize;

  @override
  String toString() =>
      'EncodedAnimation(${format.name}, ${size.width} x ${size.height}, '
      '$duration at $frameRate, $byteSize B)';
}

/// The animation could not be encoded or written.
final class AnimationEncodeFailed implements Exception {
  /// Creates the failure.
  const AnimationEncodeFailed(this.code, {this.cause});

  /// The [code] where there is no encoder ([AnimationEncoder.isAvailable]).
  static const String unavailable = 'unavailable';

  /// The [code] of a loop that is not there or is damaged.
  static const String unreadableLoop = 'unreadableLoop';

  /// The [code] of an animation larger or longer than the encoder takes.
  static const String unsupported = 'unsupported';

  /// The [code] of an animation that is over its limit of bytes at the lowest
  /// quality.
  static const String tooLarge = 'tooLarge';

  /// The [code] of a file that could not be written.
  static const String unwritable = 'unwritable';

  /// The [code] of an encode its caller gave up.
  static const String cancelled = 'cancelled';

  /// The [code] of an encoder that broke down.
  static const String encoder = 'encoder';

  /// A short, stable reason free of user content: one of the constants here,
  /// or the implementation's own.
  final String code;

  /// The underlying error, for logs; may carry user content.
  final Object? cause;

  @override
  String toString() => 'AnimationEncodeFailed($code)';
}
