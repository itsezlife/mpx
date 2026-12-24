import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_segmentation/mpx_segmentation.dart';
import 'package:mpx_segmentation_example/drawn_still.dart';

/// The system's own model against the shared contract, over drawn stills.
///
/// Android needs Google Play services, and the network the first time: the
/// model is downloaded. A device without the model (an iOS simulator) checks
/// that runs are refused, and skips the rest.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settle() => Future.delayed(const Duration(milliseconds: 500));

  SubjectSegmenterContract.run(() async {
    final segmenter = PlatformSubjectSegmenter();
    return SubjectSegmenterHarness(
      segmenter: segmenter,
      withSubject: await DrawnStill.pixels(1),
      subject: (x: DrawnStill.balls.first.x, y: DrawnStill.balls.first.y),
      empty: await DrawnStill.pixels(0),
      settle: settle,
      dispose: segmenter.dispose,
    );
  });

  test('each of two subjects gets a mask of its own, in place', () async {
    final segmenter = PlatformSubjectSegmenter()..prepare();
    addTearDown(segmenter.dispose);
    for (
      var i = 0;
      i < 200 &&
          segmenter.availability.value is SegmentationAvailability$Preparing;
      i++
    ) {
      await settle();
    }
    debugPrint('This device: ${segmenter.availability.value}');
    if (segmenter.availability.value is! SegmentationAvailability$Available) {
      return markTestSkipped('not on this device');
    }

    final clock = Stopwatch()..start();
    final found = await segmenter.segment(await DrawnStill.pixels(2));
    debugPrint('$found in ${clock.elapsedMilliseconds} ms');

    expect(found.instances, hasLength(2));
    final picked = <SegmentedInstance>{};
    for (final (:x, :y, :radius) in DrawnStill.balls) {
      final instance = found.instanceAt(x, y)!;
      picked.add(instance);
      // Upright, where the ball is, and no larger.
      expect(instance.left, closeTo(x - radius, 12));
      expect(instance.top, closeTo(y - radius, 12));
      expect(instance.size.width, closeTo(radius * 2, 24));
      expect(instance.size.height, closeTo(radius * 2, 24));
      // The corner of the bounds is ground, not ball.
      expect(instance.coverageAt(x - radius + 8, y - radius + 8), lessThan(64));
    }
    expect(picked, hasLength(2));
  });
}
