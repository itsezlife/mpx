import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// Which quality steps a video is offered, and which one it starts at.
@immutable
final class VideoLadder {
  /// Creates a ladder.
  ///
  /// With [thresholds] a source is offered one step more for each of them its
  /// long side passes; without, every step below its long side and the first
  /// that holds it whole.
  const VideoLadder({
    required this.steps,
    required this.fallback,
    this.thresholds,
    this.defaultCap,
    this.topFrom,
    this.isRememberedPerCount = false,
  });

  /// Four steps by the source's long side: all past 1280, three past 854, two
  /// past 640. The start is the remembered step, at most 1280; a file of more
  /// than 1000 MiB starts at the top.
  static const VideoLadder $Android = VideoLadder(
    steps: CompressionPreset.bySide,
    thresholds: [640, 854, 1280],
    fallback: CompressionPreset.side1280,
    defaultCap: CompressionPreset.side1280,
    topFrom: 1000 * 1024 * 1024,
    isRememberedPerCount: true,
  );

  /// Five steps, up to the one that holds the source. The start is the
  /// remembered step, or 848.
  static const VideoLadder $IOS = VideoLadder(
    steps: CompressionPreset.shared,
    fallback: CompressionPreset.medium,
  );

  /// The steps, lowest first.
  final List<CompressionPreset> steps;

  /// Long sides, lowest first, each worth one step more; null to offer up to
  /// the step that holds the source.
  final List<int>? thresholds;

  /// The start when none is remembered.
  final CompressionPreset fallback;

  /// The highest start, or null for no bound. The user may go above it.
  final CompressionPreset? defaultCap;

  /// The size of a file, in bytes, above which the start is the top step;
  /// null for never.
  final int? topFrom;

  /// Whether the last choice is kept apart for each number of steps offered:
  /// the third of four is another wish than the third of three.
  final bool isRememberedPerCount;

  /// The steps for a source of [dimensions], lowest first; never empty.
  ///
  /// A single one is the first that holds the source whole: a video with
  /// nothing to choose is not made smaller on top.
  List<CompressionPreset> offeredFor(MediaDimensions dimensions) {
    final longSide = math.max(dimensions.width, dimensions.height);
    final holding = steps.indexWhere((step) => step.maxSide >= longSide);
    final upToHolding = holding < 0 ? steps.length : holding + 1;
    final thresholds = this.thresholds;
    if (thresholds == null) return steps.sublist(0, upToHolding);
    final count = 1 + thresholds.where((side) => longSide > side).length;
    return count == 1
        ? [steps[upToHolding - 1]]
        : steps.sublist(0, math.min(count, steps.length));
  }

  /// The one of [offered] a video starts at.
  CompressionPreset defaultOf(
    List<CompressionPreset> offered, {
    CompressionPreset? remembered,
    int? sourceBytes,
  }) {
    if (topFrom case final from?
        when sourceBytes != null && sourceBytes > from) {
      return offered.last;
    }
    final wish = remembered ?? fallback;
    final cap = defaultCap;
    return nearestOf(
      offered,
      cap != null && wish.maxSide > cap.maxSide ? cap : wish,
    );
  }

  /// The highest of [offered] no larger than [step], or the lowest.
  static CompressionPreset nearestOf(
    List<CompressionPreset> offered,
    CompressionPreset step,
  ) => offered.lastWhere(
    (other) => other.maxSide <= step.maxSide,
    orElse: () => offered.first,
  );

  /// The keys the last choice may be under in an `EditorMemory`, the best
  /// first, when [offered] steps are offered. A choice is written under the
  /// first.
  List<String> memoryKeys(int offered) => isRememberedPerCount
      ? [
          for (var count = offered; count <= steps.length; count++)
            'video.step.$count',
        ]
      : const ['video.step'];

  @override
  bool operator ==(Object other) =>
      other is VideoLadder &&
      listEquals(other.steps, steps) &&
      listEquals(other.thresholds, thresholds) &&
      other.fallback == fallback &&
      other.defaultCap == defaultCap &&
      other.topFrom == topFrom &&
      other.isRememberedPerCount == isRememberedPerCount;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(steps),
    Object.hashAll(thresholds ?? const []),
    fallback,
    defaultCap,
    topFrom,
    isRememberedPerCount,
  );
}
