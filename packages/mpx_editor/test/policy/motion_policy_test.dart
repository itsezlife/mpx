import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

void main() {
  test('who has it, and for how long', () {
    for (final (platform, isSupported, longest) in [
      (EditPlatform.android, true, 3),
      (EditPlatform.iOS, true, 6),
      (EditPlatform.macOS, true, 6),
      (EditPlatform.desktop, false, null),
      (EditPlatform.web, false, null),
    ]) {
      final policy = MotionPolicy.forEnvironment(
        EditEnvironment(
          platform: platform,
          width: EditWidthClass.narrow,
          input: EditInputClass.touch,
        ),
      );
      expect(policy.isSupported, isSupported, reason: platform.name);
      if (longest != null) {
        expect(policy.photoLongest, Duration(seconds: longest));
      }
    }
  });

  group('a photo lasts until all of it begins again', () {
    for (final (name, periods, limit, android, iOS) in [
      ('one', [2000], null, 2000, 2000),
      ('one that is short, some more times', [300], null, 1200, 1200),
      ('one that is long, to the cap', [8000], null, 3000, 6000),
      ('two of a length', [2000, 2000], null, 2000, 2000),
      ('two with a multiple in reach', [1000, 1500], null, 3000, 3000),
      (
        'two with one only a longer cap reaches',
        [2000, 2500],
        null,
        3000,
        6000,
      ),
      ('two that never meet', [2017, 1999], null, 3000, 6000),
      ('three', [500, 750, 1000], null, 3000, 3000),
      ('a scenario that allows less', [2000, 1500], 2500, 2500, 2500),
      ('a scenario that allows more', [8000], 9600, 3000, 6000),
      ('one of no length beside one', [0, 2000], null, 2000, 2000),
    ]) {
      test(name, () {
        Duration length(MotionPolicy policy) => policy.photoLength([
          for (final period in periods) Duration(milliseconds: period),
        ], limit: limit == null ? null : Duration(milliseconds: limit));
        expect(length(MotionPolicy.$Android).inMilliseconds, android);
        expect(length(MotionPolicy.$IOS).inMilliseconds, iOS);
      });
    }

    test('a period measured a little off counts as what it is', () {
      expect(
        MotionPolicy.$Android.photoLength(const [
          Duration(microseconds: 2000003),
          Duration(microseconds: 999998),
        ]),
        const Duration(seconds: 2),
      );
    });
  });
}
