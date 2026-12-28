import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_video_decoder/src/animation/animation_encoding_vm.dart'
    if (dart.library.js_interop) 'package:mpx_video_decoder/src/animation/animation_encoding_js.dart';
import 'package:mpx_video_decoder/src/diagnostics/video_decode_op.dart';

/// [AnimationEncoder] over the package's own VP9 encoder: WebM with
/// transparency, up to 2048 pixels a side and 1000 frames.
///
/// The encoder is a library of its own, about a megabyte, and an app carries it
/// only when its pubspec asks (the workspace root's, in a pub workspace):
///
/// ```yaml
/// hooks:
///   user_defines:
///     mpx_video_decoder:
///       animation_encoder: true
/// ```
///
/// Without that, on the web and where the package has no library,
/// [isAvailable] is false. That is no error: whoever encodes makes a still.
///
/// Each animation is encoded on an isolate of its own, over more threads of the
/// library. With a limit of bytes it is encoded up to four times, to find the
/// quality that fills it.
final class SoftwareAnimationEncoder implements AnimationEncoder {
  /// Looks for the library, once.
  SoftwareAnimationEncoder() : this.probing($hasAnimationEncoder);

  /// Looks with [probe] instead, for a test of an app without the library.
  @visibleForTesting
  SoftwareAnimationEncoder.probing(bool Function() probe)
    : isAvailable = probe();

  @override
  final bool isAvailable;

  @override
  Future<EncodedAnimation> encodeAnimation(
    String loopPath, {
    required AnimationSpec spec,
    required String outputPath,
    ValueChanged<double>? onProgress,
    CancellationToken? cancellation,
  }) async {
    if (!isAvailable) {
      throw const AnimationEncodeFailed(AnimationEncodeFailed.unavailable);
    }
    if (cancellation?.isCancelled ?? false) {
      throw const AnimationEncodeFailed(AnimationEncodeFailed.cancelled);
    }
    try {
      return await $encodeAnimation(
        loopPath,
        spec: spec,
        outputPath: outputPath,
        onProgress: onProgress,
        cancellation: cancellation,
      );
    } on AnimationEncodeFailed catch (error, stackTrace) {
      switch (error.code) {
        case AnimationEncodeFailed.cancelled || AnimationEncodeFailed.tooLarge:
          break;
        case final code:
          MpxDiagnostics.current.emit(
            MpxEventLevel.warning,
            VideoDecodeOp.animationNotEncoded,
            fields: () => {'code': code, 'frames': spec.length},
            error: error,
            stackTrace: stackTrace,
          );
      }
      rethrow;
    }
  }
}
