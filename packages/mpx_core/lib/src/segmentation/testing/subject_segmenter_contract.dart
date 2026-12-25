import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/pixels/pixel_image.dart';
import 'package:mpx_core/src/segmentation/subject_segmenter.dart';

/// What a [SubjectSegmenter] contract run needs.
final class SubjectSegmenterHarness {
  /// Creates a harness around [segmenter].
  const SubjectSegmenterHarness({
    required this.segmenter,
    required this.withSubject,
    required this.subject,
    required this.empty,
    required this.settle,
    this.attempts = 200,
    this.dispose,
  });

  /// The implementation under test.
  final SubjectSegmenter segmenter;

  /// A still with one plain subject.
  final PixelImage withSubject;

  /// A pixel well inside that subject.
  final ({int x, int y}) subject;

  /// A still with none: one flat colour.
  final PixelImage empty;

  /// Lets the implementation's work run, a model's download included.
  final Future<void> Function() settle;

  /// How many [settle]s a test waits before it fails.
  final int attempts;

  /// Releases what the harness made.
  final FutureOr<void> Function()? dispose;
}

/// The contract every [SubjectSegmenter] meets: it makes up its mind, finds a
/// subject where there is one, answers a still without one with an empty
/// list, and refuses to run while it cannot.
///
/// On a device without segmentation the runs are checked to be refused.
abstract final class SubjectSegmenterContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<SubjectSegmenterHarness> Function() create) {
    group('SubjectSegmenter contract', () {
      late SubjectSegmenterHarness harness;
      late SubjectSegmenter segmenter;

      setUp(() async {
        harness = await create();
        segmenter = harness.segmenter;
      });
      tearDown(() => harness.dispose?.call());

      // Whether it can run, once it knows.
      Future<bool> prepared() async {
        segmenter.prepare();
        for (var i = 0; i < harness.attempts; i++) {
          switch (segmenter.availability.value) {
            case SegmentationAvailability$Available():
              return true;
            case SegmentationAvailability$Unavailable():
              return false;
            case SegmentationAvailability$Preparing(:final progress):
              if (progress != null) expect(progress, inInclusiveRange(0, 1));
              await harness.settle();
          }
        }
        fail('Still ${segmenter.availability.value}');
      }

      Future<void> expectRefused() => expectLater(
        segmenter.segment(harness.withSubject),
        throwsA(
          isA<SegmentationFailed>().having(
            (error) => error.code,
            'code',
            SegmentationFailed.unavailable,
          ),
        ),
      );

      test('makes up its mind, and keeps it when asked again', () async {
        final can = await prepared();

        expect(await prepared(), can);
      });

      test('refuses to run while it cannot', () async {
        if (segmenter.availability.value
            is! SegmentationAvailability$Available) {
          await expectRefused();
        }
        if (!await prepared()) await expectRefused();
      });

      test('finds a subject and says where it is', () async {
        if (!await prepared()) return markTestSkipped('not on this device');

        final found = await segmenter.segment(harness.withSubject);

        expect(found.size, harness.withSubject.size);
        final (:x, :y) = harness.subject;
        final instance = found.instanceAt(x, y);
        expect(instance, isNotNull);
        expect(found.instances, contains(same(instance)));
        expect(instance!.coverageAt(x, y), greaterThan(127));
      });

      test('a still without a subject has none', () async {
        if (!await prepared()) return markTestSkipped('not on this device');

        expect((await segmenter.segment(harness.empty)).instances, isEmpty);
      });
    });
  }
}
