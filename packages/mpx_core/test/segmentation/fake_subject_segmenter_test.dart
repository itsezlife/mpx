import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

PixelImage _still({required bool subject}) => PixelImage(
  size: const MediaDimensions(40, 30),
  rgba: Uint8List(40 * 30 * 4)..fillRange(0, 40 * 30 * 4, subject ? 9 : 0),
);

void main() {
  for (final (name, outcome) in const [
    ('a device that has it', SegmentationAvailability.available()),
    ('a device that has none', SegmentationAvailability.unavailable()),
  ]) {
    group(name, () {
      SubjectSegmenterContract.run(() {
        final fake = FakeSubjectSegmenter(
          availability: const SegmentationAvailability.preparing(),
          find: (still) => [
            if (still.rgba.first != 0)
              FakeSubjectSegmenter.rectangle(10, 5, 20, 20),
          ],
        );
        return SubjectSegmenterHarness(
          segmenter: fake,
          withSubject: _still(subject: true),
          subject: (x: 20, y: 15),
          empty: _still(subject: false),
          settle: () async {
            fake.availability.value = switch (fake.availability.value) {
              SegmentationAvailability$Preparing(progress: null) =>
                const SegmentationAvailability.preparing(progress: 0.5),
              SegmentationAvailability$Preparing() => outcome,
              final settled => settled,
            };
          },
        );
      });
    });
  }

  group('FakeSubjectSegmenter', () {
    test('records its runs, holds and fails as told', () async {
      final fake = FakeSubjectSegmenter()..hold = true;
      final still = _still(subject: true);
      var answered = false;
      final run = fake.segment(still).whenComplete(() => answered = true);
      await pumpEventQueue();
      expect(answered, isFalse);
      expect(fake.stills.single, same(still));

      fake.answerHeld();
      expect((await run).instances, isEmpty);

      fake
        ..hold = false
        ..failure = const SegmentationFailed('model');
      await expectLater(fake.segment(still), throwsA(same(fake.failure)));
    });

    test('counts prepares and lets the test answer them', () {
      final fake = FakeSubjectSegmenter(
        availability: const SegmentationAvailability.preparing(),
      );
      fake
        ..onPrepare = () {
          fake.availability.value = const SegmentationAvailability.available();
        }
        ..prepare();

      expect(fake.prepares, 1);
      expect(
        fake.availability.value,
        const SegmentationAvailability.available(),
      );
    });
  });

  group('SegmentedStill', () {
    test('a tap picks the subject that covers it most, by half at least', () {
      SegmentedInstance over(int left, List<int> coverage) => SegmentedInstance(
        left: left,
        top: 1,
        size: MediaDimensions(coverage.length, 1),
        coverage: Uint8List.fromList(coverage),
      );
      final back = over(0, [255, 255, 200, 127]);
      final front = over(2, [255, 100]);
      final still = SegmentedStill(
        size: const MediaDimensions(5, 3),
        instances: [back, front],
      );

      expect(still.instanceAt(0, 1), same(back));
      expect(still.instanceAt(2, 1), same(front));
      expect(still.instanceAt(3, 1), isNull, reason: 'under half');
      expect(still.instanceAt(0, 0), isNull, reason: 'above');
      expect(still.instanceAt(4, 1), isNull, reason: 'beside');
      expect(still.instanceAt(-1, 1), isNull, reason: 'off the still');
    });

    test('refuses a mask of another size and a subject outside the still', () {
      expect(
        () => SegmentedInstance(
          left: 0,
          top: 0,
          size: const MediaDimensions(2, 2),
          coverage: Uint8List(3),
        ),
        throwsArgumentError,
      );
      expect(
        () => FakeSubjectSegmenter.rectangle(-1, 0, 2, 2),
        throwsArgumentError,
      );
      expect(
        () => SegmentedStill(
          size: const MediaDimensions(4, 4),
          instances: [FakeSubjectSegmenter.rectangle(3, 0, 2, 2)],
        ),
        throwsArgumentError,
      );
    });
  });
}
