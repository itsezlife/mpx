import 'package:meta/meta.dart';
import 'package:mpx_core/src/preparation/compression_preset.dart';

/// What the user chose about the file to make, beside the edit recipe: it
/// changes how well the result is kept, not how it looks, so choosing it does
/// not make an item edited.
@immutable
final class ExportSettings {
  /// Creates the settings; without arguments, nothing was chosen.
  const ExportSettings({this.videoStep, this.photoHd = false});

  /// The compression step of a video, or null for the default of the
  /// platform's ladder.
  final CompressionPreset? videoStep;

  /// Whether a photo goes in high quality.
  final bool photoHd;

  /// These settings with a video at [videoStep], or at the default when null.
  ExportSettings withVideoStep(CompressionPreset? videoStep) =>
      ExportSettings(videoStep: videoStep, photoHd: photoHd);

  /// These settings with a photo in high quality or not.
  ExportSettings withPhotoHd({required bool photoHd}) =>
      ExportSettings(videoStep: videoStep, photoHd: photoHd);

  @override
  bool operator ==(Object other) =>
      other is ExportSettings &&
      other.videoStep == videoStep &&
      other.photoHd == photoHd;

  @override
  int get hashCode => Object.hash(videoStep, photoHd);

  @override
  String toString() =>
      'ExportSettings(video: ${videoStep?.name}, photoHd: $photoHd)';
}
