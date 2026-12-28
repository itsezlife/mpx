import 'package:meta/meta.dart';

/// The file format of an exported still.
enum StillFormat {
  /// Small, without alpha.
  jpeg(hasAlpha: false),

  /// Lossless, with alpha.
  png(hasAlpha: true),

  /// Small, with alpha; not every platform can write it.
  webp(hasAlpha: true);

  const StillFormat({required this.hasAlpha});

  /// Whether it can hold transparency.
  final bool hasAlpha;
}

/// What a host wants an exported still to be.
///
/// It is const data, so a purpose (an avatar, a sticker, a wallpaper) is a
/// spec and not a code path of its own.
@immutable
final class OutputSpec {
  /// Creates the spec. [alpha] needs a [format] that has it, and a [clip]
  /// needs [alpha], or its corners would have no colour.
  const OutputSpec({
    this.maxSide = 2560,
    this.upscale = false,
    this.format = StillFormat.jpeg,
    this.quality = 87,
    this.alpha = false,
    this.clip,
  }) : assert(maxSide > 0, 'maxSide must be positive.'),
       assert(quality >= 0 && quality <= 100, 'quality is 0 to 100.'),
       assert(
         !alpha || format != StillFormat.jpeg,
         'JPEG holds no alpha; choose another format.',
       ),
       assert(clip == null || alpha, 'A clip needs alpha.');

  /// The longest side of the result, in pixels.
  final int maxSide;

  /// Whether a smaller result is scaled up until its longest side is
  /// [maxSide], for a use that needs one exact size.
  final bool upscale;

  /// The file format.
  final StillFormat format;

  /// The encoder's quality, 0 to 100; a lossless [format] ignores it.
  final int quality;

  /// Whether transparency is kept; without it the result is opaque.
  final bool alpha;

  /// The shape the result is cut to, after the recipe's geometry; null for
  /// the whole rectangle.
  final OutputClip? clip;

  /// This spec with the given fields replaced; [withClip] sets [clip].
  OutputSpec copyWith({
    int? maxSide,
    bool? upscale,
    StillFormat? format,
    int? quality,
    bool? alpha,
  }) => OutputSpec(
    maxSide: maxSide ?? this.maxSide,
    upscale: upscale ?? this.upscale,
    format: format ?? this.format,
    quality: quality ?? this.quality,
    alpha: alpha ?? this.alpha,
    clip: clip,
  );

  /// This spec cut to [clip], or not cut when null.
  OutputSpec withClip(OutputClip? clip) => OutputSpec(
    maxSide: maxSide,
    upscale: upscale,
    format: format,
    quality: quality,
    alpha: alpha,
    clip: clip,
  );

  @override
  bool operator ==(Object other) =>
      other is OutputSpec &&
      other.maxSide == maxSide &&
      other.upscale == upscale &&
      other.format == format &&
      other.quality == quality &&
      other.alpha == alpha &&
      other.clip == clip;

  @override
  int get hashCode =>
      Object.hash(maxSide, upscale, format, quality, alpha, clip);

  @override
  String toString() =>
      'OutputSpec($maxSide px, ${format.name} $quality, alpha: $alpha, '
      'clip: $clip)';
}

/// A shape a result is cut to.
@immutable
sealed class OutputClip {
  const OutputClip();

  /// The ellipse that touches the four sides: a circle in a square.
  const factory OutputClip.ellipse() = OutputClip$Ellipse;

  /// The rectangle with corners of [radius], a fraction of the shorter side
  /// from 0 to 0.5.
  const factory OutputClip.roundedRect(double radius) = OutputClip$RoundedRect;
}

/// See [OutputClip.ellipse].
final class OutputClip$Ellipse extends OutputClip {
  /// Creates the clip.
  const OutputClip$Ellipse();

  @override
  bool operator ==(Object other) => other is OutputClip$Ellipse;

  @override
  int get hashCode => (OutputClip$Ellipse).hashCode;

  @override
  String toString() => 'OutputClip.ellipse()';
}

/// See [OutputClip.roundedRect].
final class OutputClip$RoundedRect extends OutputClip {
  /// Creates the clip.
  const OutputClip$RoundedRect(this.radius)
    : assert(radius >= 0 && radius <= 0.5, 'radius is 0 to 0.5.');

  /// The corners' radius as a fraction of the shorter side.
  final double radius;

  @override
  bool operator ==(Object other) =>
      other is OutputClip$RoundedRect && other.radius == radius;

  @override
  int get hashCode => Object.hash(OutputClip$RoundedRect, radius);

  @override
  String toString() => 'OutputClip.roundedRect($radius)';
}
