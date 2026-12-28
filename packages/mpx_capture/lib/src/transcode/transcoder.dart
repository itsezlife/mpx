import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_core/mpx_core.dart';

/// One video to compress before send.
@immutable
final class TranscodeRequest {
  /// Asks to compress the video at [sourcePath] into [outputPath] at
  /// [preset], with [edits] applied.
  const TranscodeRequest({
    required this.sourcePath,
    required this.outputPath,
    required this.preset,
    this.edits,
    this.excerpt,
  });

  /// Absolute path of the video to compress.
  final String sourcePath;

  /// Absolute path of the MP4 to write; an existing file is replaced. The
  /// directory must exist.
  final String outputPath;

  /// The step of the shared table to compress at, or null to keep the
  /// source's size and bitrate. A step chosen in [edits] comes first.
  final CompressionPreset? preset;

  /// What the user changed, or null for the video as it is.
  final PreparationEdits? edits;

  /// The range of the source to make instead of the whole, as the whole would
  /// be made: for looking at. Null for an export.
  final VideoTrim? excerpt;

  @override
  String toString() =>
      'TranscodeRequest($sourcePath -> $outputPath, $preset'
      '${edits == null ? '' : ', edited'}'
      '${excerpt == null ? '' : ', excerpt'})';
}

/// Compresses a picked video against the shared [CompressionPreset] table
/// before it is sent.
///
/// The output is an MP4 with H.264 video at the plan's size and bitrate
/// (`TranscodePlan`) and AAC audio, a keyframe every second; a source whose
/// samples would not change is remuxed instead. The job reports bytes
/// written and the encode position while it runs, and the final size and
/// whether the file's head was rewritten when it finishes.
///
/// Implementations: `PlatformTranscoder` (the platform encoders) and the fake
/// in `testing.dart`; both meet `TranscoderContract`.
abstract interface class Transcoder {
  /// Reads what compression needs to know about the video at [path].
  ///
  /// Throws [CaptureFailed] when it is not a readable video.
  Future<SourceVideo> probe(String path);

  /// Starts compressing [request.sourcePath]. The job fails with
  /// [CaptureFailed] when the source is not a readable video or encoding
  /// fails; its output file is deleted then, and on cancel. Edits the
  /// transcoder cannot apply fail it with the code
  /// [PreparationFailed.unsupportedEdits]: none is ever left out silently.
  ///
  /// An excerpt gives way: an export that comes cancels it, and one asked for
  /// while an export runs or waits fails with the code `busy`.
  CaptureJob compress(TranscodeRequest request);
}
