import 'package:meta/meta.dart';
import 'package:mpx_core/src/edit/output_spec.dart';
import 'package:mpx_core/src/preparation/compression_preset.dart';

/// What the user chose about the file to make, beside the edit recipe: it
/// changes how well the result is kept, not how it looks, so choosing it does
/// not make an item edited.
@immutable
final class ExportSettings {
  /// Creates the settings; without arguments, nothing was chosen.
  const ExportSettings({
    this.videoStep,
    this.photoHd = false,
    this.cornerRadius,
  }) : assert(
         cornerRadius == null || (cornerRadius >= 0 && cornerRadius <= 0.5),
         'cornerRadius is 0 to 0.5.',
       );

  /// The compression step of a video, or null for the default of the
  /// platform's ladder.
  final CompressionPreset? videoStep;

  /// Whether a photo goes in high quality.
  final bool photoHd;

  /// The corners of a picture that is cut to a rounded rectangle, as a
  /// fraction of its shorter side; null for those the output asks for.
  final double? cornerRadius;

  /// These settings with a video at [videoStep], or at the default when null.
  ExportSettings withVideoStep(CompressionPreset? videoStep) => ExportSettings(
    videoStep: videoStep,
    photoHd: photoHd,
    cornerRadius: cornerRadius,
  );

  /// These settings with a photo in high quality or not.
  ExportSettings withPhotoHd({required bool photoHd}) => ExportSettings(
    videoStep: videoStep,
    photoHd: photoHd,
    cornerRadius: cornerRadius,
  );

  /// These settings with corners of [cornerRadius], or the output's own when
  /// null.
  ExportSettings withCornerRadius(double? cornerRadius) => ExportSettings(
    videoStep: videoStep,
    photoHd: photoHd,
    cornerRadius: cornerRadius,
  );

  /// The still to make under these settings: [output], or [hd] where the photo
  /// goes in high quality and there is one, with the chosen corners where it
  /// has round ones.
  OutputSpec outputOf(OutputSpec output, {OutputSpec? hd}) {
    final spec = photoHd ? hd ?? output : output;
    return switch ((spec.clip, cornerRadius)) {
      (OutputClip$RoundedRect(), final radius?) => spec.withClip(
        OutputClip.roundedRect(radius),
      ),
      _ => spec,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is ExportSettings &&
      other.videoStep == videoStep &&
      other.photoHd == photoHd &&
      other.cornerRadius == cornerRadius;

  @override
  int get hashCode => Object.hash(videoStep, photoHd, cornerRadius);

  @override
  String toString() =>
      'ExportSettings(video: ${videoStep?.name}, photoHd: $photoHd, '
      'corners: $cornerRadius)';
}
