import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

/// Rows S-140 to S-143 of the record session's table: V-15, R-51, R-52.
void main() {
  RecordTrim range(int from, int to) =>
      RecordTrim(Duration(milliseconds: from), Duration(milliseconds: to));
  const take = Duration(seconds: 10);

  test('S-140 (V-15, R-51) from which length a take can be cut', () {
    bool offers(RecordTrimRules rules, int milliseconds) =>
        rules.offersFor(Duration(milliseconds: milliseconds));
    expect(offers(RecordTrimRules.android, 700), isTrue);
    expect(offers(RecordTrimRules.ios, 1999), isFalse);
    expect(offers(RecordTrimRules.ios, 2000), isTrue);
    expect(offers(RecordTrimRules.desktop, 1000), isTrue);
  });

  test('(V-15, R-52) the shortest part a skin lets its handles reach', () {
    Duration shortest(
      RecordTrimRules rules,
      double width, [
      double centre = 0,
    ]) => rules.shortestIn(take, width: width, centre: centre);
    // 400 wide for 10 s is 40 a second.
    expect(shortest(RecordTrimRules.android, 400), const Duration(seconds: 1));
    expect(shortest(RecordTrimRules.android, 200), const Duration(seconds: 2));
    expect(
      shortest(RecordTrimRules.ios, 400),
      const Duration(milliseconds: 1400),
    );
    expect(shortest(RecordTrimRules.ios, 800), const Duration(seconds: 1));
    expect(
      shortest(RecordTrimRules.desktop, 400),
      const Duration(milliseconds: 200),
    );
    expect(
      shortest(RecordTrimRules.desktop, 400, 60),
      const Duration(milliseconds: 1500),
    );
    // Never more than there is, and no division by a skin not laid out yet.
    expect(shortest(RecordTrimRules.android, 20), take);
    expect(shortest(RecordTrimRules.android, 0), const Duration(seconds: 1));
  });

  group('fit', () {
    RecordTrim? fit(RecordTrim range, {bool keepsEnd = false}) =>
        RecordTrimRules.android.fit(range, take, keepsEnd: keepsEnd);

    test('leaves a good range alone', () {
      expect(fit(range(1000, 2000)), range(1000, 2000));
    });

    test('S-141 (V-15, R-52) widens one that is too short', () {
      expect(fit(range(3000, 3100)), range(3000, 4000));
      expect(fit(range(3900, 4000), keepsEnd: true), range(3000, 4000));
      // Where there is no room on that side, on the other.
      expect(fit(range(9900, 9950)), range(9000, 10000));
      expect(fit(range(50, 100), keepsEnd: true), range(0, 1000));
      expect(fit(range(5000, 4000)), range(5000, 6000));
    });

    test('S-142 (V-15, R-52) all of it is no cut', () {
      expect(fit(range(0, 10000)), isNull);
      expect(
        RecordTrimRules.android.fit(
          range(100, 900),
          const Duration(milliseconds: 900),
        ),
        isNull,
      );
    });

    test('S-143 (V-15) holds it inside the take', () {
      expect(fit(range(-500, 3000)), range(0, 3000));
      expect(fit(range(7000, 20000)), range(7000, 10000));
      expect(fit(range(-1, 99999)), isNull);
    });
  });

  test('a host changes one value', () {
    final rules = RecordTrimRules.ios.copyWith(shortest: take);
    expect(rules.shortest, take);
    expect(rules.shortestWidth, RecordTrimRules.ios.shortestWidth);
    expect(rules, isNot(RecordTrimRules.ios));
  });
}
