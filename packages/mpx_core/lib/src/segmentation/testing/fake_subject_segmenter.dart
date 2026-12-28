import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/pixels/pixel_image.dart';
import 'package:mpx_core/src/segmentation/segmented_still.dart';
import 'package:mpx_core/src/segmentation/subject_segmenter.dart';

/// A [SubjectSegmenter] for tests: it finds what [find] says, by default
/// nothing, and is as available as the test makes it.
final class FakeSubjectSegmenter implements SubjectSegmenter {
  /// Creates a segmenter that starts as [availability].
  FakeSubjectSegmenter({
    SegmentationAvailability availability =
        const SegmentationAvailability.available(),
    this.find = _nothing,
  }) : availability = ValueNotifier(availability);

  /// Writable, so the test moves it.
  @override
  final ValueNotifier<SegmentationAvailability> availability;

  /// What is found in a still.
  List<SegmentedInstance> Function(PixelImage still) find;

  /// Runs at each [prepare].
  VoidCallback? onPrepare;

  /// How many times [prepare] was called.
  int get prepares => _prepares;
  int _prepares = 0;

  /// The stills segmented, oldest first.
  final List<PixelImage> stills = [];

  /// Fails the next runs with this, while it is set.
  SegmentationFailed? failure;

  /// Whether answers wait for [answerHeld].
  bool hold = false;

  final List<Completer<void>> _held = [];

  /// Answers every held run.
  void answerHeld() {
    final held = List.of(_held);
    _held.clear();
    for (final run in held) {
      run.complete();
    }
  }

  @override
  void prepare() {
    _prepares++;
    onPrepare?.call();
  }

  @override
  Future<SegmentedStill> segment(PixelImage still) async {
    if (availability.value is! SegmentationAvailability$Available) {
      throw const SegmentationFailed(SegmentationFailed.unavailable);
    }
    stills.add(still);
    if (hold) {
      final gate = Completer<void>();
      _held.add(gate);
      await gate.future;
    }
    if (failure case final failure?) throw failure;
    return SegmentedStill(size: still.size, instances: find(still));
  }

  /// A subject that fills a rectangle, wholly covered.
  static SegmentedInstance rectangle(
    int left,
    int top,
    int width,
    int height,
  ) => SegmentedInstance(
    left: left,
    top: top,
    size: MediaDimensions(width, height),
    coverage: Uint8List(width * height)..fillRange(0, width * height, 0xFF),
  );

  static List<SegmentedInstance> _nothing(PixelImage still) => const [];
}
