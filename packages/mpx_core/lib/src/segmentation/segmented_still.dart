import 'dart:typed_data';

import 'package:mpx_core/src/identity/media_descriptor.dart';

/// The subjects found in one still, each with a mask of its own.
///
/// No subject is an empty list, not a failure. Picking one by a tap is a
/// lookup here ([instanceAt]), never a second run.
final class SegmentedStill {
  /// Creates the result for a still of [size]. Throws an [ArgumentError] when
  /// an instance reaches outside it.
  SegmentedStill({
    required this.size,
    required Iterable<SegmentedInstance> instances,
  }) : instances = List.unmodifiable(instances) {
    for (final instance in this.instances) {
      if (instance.left + instance.size.width > size.width ||
          instance.top + instance.size.height > size.height) {
        throw ArgumentError.value(instance, 'instances', 'Outside $size');
      }
    }
  }

  /// The size of the still, in pixels: the space of every instance.
  final MediaDimensions size;

  /// The subjects, in the order the model gave them. A model that knows only
  /// "subject or not" gives one.
  final List<SegmentedInstance> instances;

  /// The subject that covers the pixel at [x], [y] most, or null when none
  /// covers half of it.
  SegmentedInstance? instanceAt(int x, int y) {
    SegmentedInstance? best;
    var most = 127;
    for (final instance in instances) {
      final coverage = instance.coverageAt(x, y);
      if (coverage > most) (best, most) = (instance, coverage);
    }
    return best;
  }

  @override
  String toString() => 'SegmentedStill($size, ${instances.length} instances)';
}

/// One subject of a [SegmentedStill]: a greyscale mask and where it lies.
///
/// The mask covers the subject's bounds only. A mask over the whole still for
/// every subject would cost its area times their number.
final class SegmentedInstance {
  /// Creates the subject over [coverage], without a copy. Throws an
  /// [ArgumentError] when the place is before the origin or the length is not
  /// one byte for each pixel of [size].
  SegmentedInstance({
    required this.left,
    required this.top,
    required this.size,
    required this.coverage,
  }) {
    if (left < 0 || top < 0) {
      throw ArgumentError('Not a place in a still: $left, $top');
    }
    if (coverage.length != size.width * size.height) {
      throw ArgumentError.value(
        coverage.length,
        'coverage',
        'Not the mask of $size',
      );
    }
  }

  /// The left edge of the bounds, in the still's pixels.
  final int left;

  /// The top edge of the bounds, in the still's pixels.
  final int top;

  /// The size of the bounds, and of the mask, in the still's pixels.
  final MediaDimensions size;

  /// How much of each pixel belongs to the subject, 0 to 255, in rows top to
  /// bottom with no padding.
  final Uint8List coverage;

  /// The coverage of the still's pixel at [x], [y]; 0 outside the bounds.
  int coverageAt(int x, int y) {
    final column = x - left;
    final row = y - top;
    return column < 0 || row < 0 || column >= size.width || row >= size.height
        ? 0
        : coverage[row * size.width + column];
  }

  @override
  String toString() => 'SegmentedInstance($left, $top, $size)';
}
