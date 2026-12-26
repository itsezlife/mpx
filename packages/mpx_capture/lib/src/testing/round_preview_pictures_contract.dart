import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/src/round/round_preview_pictures.dart';
import 'package:mpx_core/mpx_core.dart';

/// What a [RoundPreviewPictures] contract run needs.
final class RoundPreviewPicturesHarness {
  /// Creates a harness around [pictures].
  const RoundPreviewPicturesHarness({
    required this.pictures,
    required this.take,
    required this.showFrame,
  });

  /// The implementation under test.
  final RoundPreviewPictures pictures;

  /// A round video it can show.
  final RecordedTake take;

  /// Lets the picture opened last give a frame, or have the time to.
  final FutureOr<void> Function() showFrame;
}

/// The contract every [RoundPreviewPictures] meets; see its documentation.
abstract final class RoundPreviewPicturesContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<RoundPreviewPicturesHarness> Function() create) {
    group('RoundPreviewPictures contract', () {
      late RoundPreviewPicturesHarness harness;
      setUp(() async => harness = await create());

      test('has a handle from the first frame on', () async {
        final opened = harness.pictures.open(harness.take);
        addTearDown(opened.close);
        expect(opened.picture.value, isNull);
        var told = 0;
        opened.picture.addListener(() => told++);
        await harness.showFrame();
        expect(opened.picture.value, isNotNull);
        expect(told, greaterThan(0));
      });

      test('is silent once closed, and closes twice', () async {
        final opened = harness.pictures.open(harness.take);
        var told = 0;
        opened
          ..picture.addListener(() => told++)
          ..close()
          ..close();
        await harness.showFrame();
        expect(told, 0);
      });
    });
  }
}
