import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/sound/ear/raise_detector.dart';

/// What a [RaiseDetector] contract run needs besides the detector.
final class RaiseDetectorHarness {
  /// Creates a harness around [detector].
  const RaiseDetectorHarness({
    required this.detector,
    required this.raise,
    required this.lower,
  });

  /// The detector under test, of a phone away from the ear.
  final RaiseDetector detector;

  /// Raises the phone to the ear.
  final FutureOr<void> Function() raise;

  /// Takes it away.
  final FutureOr<void> Function() lower;
}

/// The contract every [RaiseDetector] meets; see its documentation.
abstract final class RaiseDetectorContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<RaiseDetectorHarness> Function() create) {
    group('RaiseDetector contract', () {
      late RaiseDetectorHarness harness;
      late RaiseDetector detector;
      late List<String> told;
      var mayStart = true;

      final surface = RaiseSurface(
        mayStart: () => mayStart,
        onRaised: (_) => told.add('raised'),
        onLowered: () => told.add('lowered'),
      );

      setUp(() async {
        mayStart = true;
        told = [];
        harness = await create();
        detector = harness.detector
          ..addEarListener(() => told.add('ear: ${detector.isAtEar}'));
        await pumpEventQueue();
      });
      tearDown(() => detector.dispose());

      Future<void> raise() async {
        await harness.raise();
        await pumpEventQueue();
      }

      Future<void> lower() async {
        await harness.lower();
        await pumpEventQueue();
      }

      test('for nothing, it is never at the ear', () async {
        detector.enter(surface);
        await raise();
        expect(detector.isAtEar, isFalse);
        expect(told, isEmpty);
      });

      test('at rest, the surface is told of a raise and its end', () async {
        detector
          ..enter(surface)
          ..use(RaiseUse.start);
        await raise();
        await lower();
        expect(told, ['ear: true', 'raised', 'ear: false', 'lowered']);
      });

      test('but not when it may not start anything', () async {
        mayStart = false;
        detector
          ..enter(surface)
          ..use(RaiseUse.start);
        await raise();
        await lower();
        expect(told, isEmpty);
      });

      test('nor once it left', () async {
        detector
          ..enter(surface)
          ..leave(surface)
          ..use(RaiseUse.start);
        await raise();
        expect(told, isEmpty);
      });

      test('listening moves without a word to the surface', () async {
        detector
          ..enter(surface)
          ..use(RaiseUse.listen);
        await raise();
        await lower();
        expect(told, ['ear: true', 'ear: false']);
      });

      test('it leaves the ear when that is for nothing any more', () async {
        detector
          ..enter(surface)
          ..use(RaiseUse.listen);
        await raise();
        detector.use(RaiseUse.none);
        expect(told, ['ear: true', 'ear: false']);
      });

      test('disposed, it tells nothing', () async {
        detector
          ..enter(surface)
          ..use(RaiseUse.start);
        await pumpEventQueue();
        await detector.dispose();
        await detector.dispose();
        await raise();
        expect(detector.isAtEar, isFalse);
        expect(told, isEmpty);
      });
    });
  }
}
