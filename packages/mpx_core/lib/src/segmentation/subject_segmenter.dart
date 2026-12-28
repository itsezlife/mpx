import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/pixels/pixel_image.dart';
import 'package:mpx_core/src/segmentation/segmented_still.dart';

/// The seam through which the subjects of a still are found, to cut one out.
///
/// Implemented by the segmentation package over the platform's own models; a
/// host may bring another. An editor without one offers no automatic cut, and
/// cutting by hand works either way.
///
/// `SubjectSegmenterContract` (in `testing.dart`) holds every implementation
/// to this.
abstract interface class SubjectSegmenter {
  /// Whether [segment] can run now.
  ValueListenable<SegmentationAvailability> get availability;

  /// Looks whether segmentation is there and gets its model when the platform
  /// has to fetch one; [availability] says what came of it. Doing it again
  /// looks again, and never starts a second fetch beside a running one.
  void prepare();

  /// The subjects of [still], off the UI isolate. An empty result means none
  /// was found. A caller that no longer wants the answer ignores it.
  ///
  /// Fails with a [SegmentationFailed], with
  /// [SegmentationFailed.unavailable] while [availability] is not
  /// [SegmentationAvailability$Available].
  Future<SegmentedStill> segment(PixelImage still);
}

/// Whether a [SubjectSegmenter] can run.
@immutable
sealed class SegmentationAvailability {
  const SegmentationAvailability();

  /// It can.
  const factory SegmentationAvailability.available() =
      SegmentationAvailability$Available;

  /// Not yet: its model is being fetched, or nobody has looked.
  const factory SegmentationAvailability.preparing({double? progress}) =
      SegmentationAvailability$Preparing;

  /// Not on this device.
  const factory SegmentationAvailability.unavailable() =
      SegmentationAvailability$Unavailable;
}

/// See [SegmentationAvailability.available].
final class SegmentationAvailability$Available
    extends SegmentationAvailability {
  /// Creates the state.
  const SegmentationAvailability$Available();

  @override
  bool operator ==(Object other) => other is SegmentationAvailability$Available;

  @override
  int get hashCode => (SegmentationAvailability$Available).hashCode;

  @override
  String toString() => 'SegmentationAvailability.available';
}

/// See [SegmentationAvailability.preparing].
final class SegmentationAvailability$Preparing
    extends SegmentationAvailability {
  /// Creates the state.
  const SegmentationAvailability$Preparing({this.progress});

  /// How much of the model is there, 0 to 1; null when it is not known.
  final double? progress;

  @override
  bool operator ==(Object other) =>
      other is SegmentationAvailability$Preparing && other.progress == progress;

  @override
  int get hashCode => Object.hash(SegmentationAvailability$Preparing, progress);

  @override
  String toString() => 'SegmentationAvailability.preparing($progress)';
}

/// See [SegmentationAvailability.unavailable].
final class SegmentationAvailability$Unavailable
    extends SegmentationAvailability {
  /// Creates the state.
  const SegmentationAvailability$Unavailable();

  @override
  bool operator ==(Object other) =>
      other is SegmentationAvailability$Unavailable;

  @override
  int get hashCode => (SegmentationAvailability$Unavailable).hashCode;

  @override
  String toString() => 'SegmentationAvailability.unavailable';
}

/// A still could not be segmented.
final class SegmentationFailed implements Exception {
  /// Creates the failure.
  const SegmentationFailed(this.code, {this.cause});

  /// The [code] of a run while segmentation is not available.
  static const String unavailable = 'unavailable';

  /// A short, stable reason free of user content: [unavailable], or the
  /// implementation's own.
  final String code;

  /// The underlying error, for logs; may carry user content.
  final Object? cause;

  @override
  String toString() => 'SegmentationFailed($code)';
}
