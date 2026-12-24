import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// How a [CompressionPreset] (an `mpx_core` value) applies to a source.
extension CompressionPresetPlan on CompressionPreset {
  /// What compressing [source] at this step produces.
  ///
  /// The long side is scaled down to `maxSide` (never up), both sides rounded
  /// to even pixels as H.264 needs. The video bitrate is `videoBitrate` or
  /// the source's, whichever is lower. An H.264 source whose size and bitrate
  /// would not change is passed through: remuxed, not re-encoded.
  CompressionPlan planFor(SourceVideo source) =>
      CompressionPlan.of(source, step: this);
}

/// The video codec of a source, as far as compression cares.
enum SourceCodec {
  /// H.264 / AVC: the codec the presets write, so a source can pass through.
  h264,

  /// H.265 / HEVC.
  hevc,

  /// Any other codec.
  other,
}

/// What a [Transcoder] reads from a video before compressing it.
@immutable
final class SourceVideo {
  /// Describes a source video.
  const SourceVideo({
    required this.dimensions,
    required this.duration,
    required this.codec,
    this.videoBitrate,
    this.frameRate,
    this.hasAudio = true,
  });

  /// The frame size as displayed, after the track's rotation.
  final MediaDimensions dimensions;

  /// The playing time.
  final Duration duration;

  /// The video codec.
  final SourceCodec codec;

  /// The video track's bitrate in bits per second, when the container tells.
  final int? videoBitrate;

  /// Frames a second, when the container tells.
  final double? frameRate;

  /// Whether the source has an audio track.
  final bool hasAudio;

  /// This source with a frame of [dimensions].
  SourceVideo withDimensions(MediaDimensions dimensions) => SourceVideo(
    dimensions: dimensions,
    duration: duration,
    codec: codec,
    videoBitrate: videoBitrate,
    frameRate: frameRate,
    hasAudio: hasAudio,
  );

  @override
  bool operator ==(Object other) =>
      other is SourceVideo &&
      other.dimensions == dimensions &&
      other.duration == duration &&
      other.codec == codec &&
      other.videoBitrate == videoBitrate &&
      other.frameRate == frameRate &&
      other.hasAudio == hasAudio;

  @override
  int get hashCode => Object.hash(
    dimensions,
    duration,
    codec,
    videoBitrate,
    frameRate,
    hasAudio,
  );

  @override
  String toString() =>
      'SourceVideo($dimensions, $duration, $codec, '
      '${videoBitrate ?? '?'} bps, ${frameRate ?? '?'} fps, '
      'audio: $hasAudio)';
}

/// The concrete output of one compression: a [CompressionPreset], or none,
/// applied to one [SourceVideo].
@immutable
final class CompressionPlan {
  /// Creates a plan.
  const CompressionPlan({
    required this.size,
    required this.videoBitrate,
    required this.audioBitrate,
    required this.audioChannels,
    required this.passthrough,
  });

  /// What compressing [source] at [step] produces
  /// ([CompressionPresetPlan.planFor]); with no [step], as large and as heavy
  /// as the source.
  ///
  /// [redrawn] says that the source's samples cannot be sent as they are: its
  /// frames are drawn anew ([source] then has the size they are drawn from),
  /// or its start is cut off. They are encoded whatever else holds. With no step an H.264 source is otherwise passed through, and
  /// anything else encoded at the source's size.
  factory CompressionPlan.of(
    SourceVideo source, {
    CompressionPreset? step,
    bool redrawn = false,
  }) {
    final frame = source.dimensions;
    final longSide = math.max(frame.width, frame.height);
    final scale = step == null || longSide <= step.maxSide
        ? 1.0
        : step.maxSide / longSide;
    final encoded = MediaDimensions(
      _even(frame.width * scale),
      _even(frame.height * scale),
    );
    final sourceBitrate = source.videoBitrate;
    final passthrough =
        !redrawn &&
        source.codec == SourceCodec.h264 &&
        (step == null ||
            encoded == frame &&
                sourceBitrate != null &&
                sourceBitrate <= step.videoBitrate);
    final rates = step ?? CompressionPreset.veryHigh;
    return CompressionPlan(
      size: passthrough ? frame : encoded,
      videoBitrate: switch (sourceBitrate) {
        null => rates.videoBitrate,
        final own when step == null => own,
        final own => math.min(rates.videoBitrate, own),
      },
      audioBitrate: rates.audioBitrate,
      audioChannels: rates.audioChannels,
      passthrough: passthrough,
    );
  }

  // Rounds to the nearest pixel, then down to even; never below 2.
  static int _even(double side) => math.max(2, side.round() & ~1);

  /// The output frame size as displayed.
  final MediaDimensions size;

  /// The video bitrate in bits per second.
  final int videoBitrate;

  /// The audio bitrate in bits per second.
  final int audioBitrate;

  /// The audio channel count.
  final int audioChannels;

  /// Whether the source is remuxed instead of re-encoded: its samples go
  /// as they are, its metadata does not (a remux, like a re-encode, keeps
  /// only what plays it, such as the orientation, and is dated at the
  /// compression).
  final bool passthrough;

  @override
  bool operator ==(Object other) =>
      other is CompressionPlan &&
      other.size == size &&
      other.videoBitrate == videoBitrate &&
      other.audioBitrate == audioBitrate &&
      other.audioChannels == audioChannels &&
      other.passthrough == passthrough;

  @override
  int get hashCode =>
      Object.hash(size, videoBitrate, audioBitrate, audioChannels, passthrough);

  @override
  String toString() =>
      'CompressionPlan($size, $videoBitrate bps, $audioBitrate bps x '
      '$audioChannels, passthrough: $passthrough)';
}
