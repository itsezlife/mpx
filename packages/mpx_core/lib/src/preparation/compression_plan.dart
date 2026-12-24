import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/preparation/compression_preset.dart';
import 'package:mpx_core/src/preparation/source_video.dart';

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

  /// What compressing [source] at [step] produces; with no [step], as large
  /// and as heavy as the source.
  ///
  /// The long side is scaled down to the step's (never up), both sides rounded
  /// to even pixels as H.264 needs. The video bitrate is the step's for that
  /// frame ([CompressionPreset.videoBitrateFor]) or the source's, whichever is
  /// lower. An H.264 source whose size and bitrate would not change is passed
  /// through: remuxed, not re-encoded.
  ///
  /// [redrawn] says that the source's samples cannot be sent as they are: its
  /// frames are drawn anew ([source] then has the size they are drawn from),
  /// or its start is cut off. They are encoded whatever else holds. With no
  /// step an H.264 source is otherwise passed through, and anything else
  /// encoded at the source's size.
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
    final rates = step ?? CompressionPreset.veryHigh;
    final rate = rates.videoBitrateFor(encoded);
    final passthrough =
        !redrawn &&
        source.codec == SourceCodec.h264 &&
        (step == null ||
            encoded == frame && sourceBitrate != null && sourceBitrate <= rate);
    return CompressionPlan(
      size: passthrough ? frame : encoded,
      videoBitrate: switch (sourceBitrate) {
        null => rate,
        final own when step == null => own,
        final own => math.min(rate, own),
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
