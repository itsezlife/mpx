import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// The web hook behind `SoftwareAnimationEncoder.isAvailable`: a browser loads
/// no native library.
bool $hasAnimationEncoder() => false;

/// The web hook behind `SoftwareAnimationEncoder.encodeAnimation`.
Future<EncodedAnimation> $encodeAnimation(
  String loopPath, {
  required AnimationSpec spec,
  required String outputPath,
  ValueChanged<double>? onProgress,
  CancellationToken? cancellation,
}) => Future.error(
  const AnimationEncodeFailed(AnimationEncodeFailed.unavailable),
);
