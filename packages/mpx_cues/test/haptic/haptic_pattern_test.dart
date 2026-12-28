import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_cues/mpx_cues.dart';

void main() {
  const none = Duration.zero;
  const short = Duration(milliseconds: 100);
  const long = Duration(milliseconds: 200);

  HapticPattern of(List<HapticSegment> segments) =>
      HapticPattern(segments, nearest: HapticKind.notification);

  test('lengths in turn are waits and pulses, a wait first', () {
    expect(
      HapticPattern.alternating(const [
        none,
        long,
        short,
      ], nearest: HapticKind.notification),
      of(const [
        HapticSegment.off(none),
        HapticSegment.on(long),
        HapticSegment.off(short),
      ]),
    );
  });

  for (final (what, segments, steps) in [
    (
      'what has no length is left out, and what it parted joined',
      const [
        HapticSegment.off(none),
        HapticSegment.on(short),
        HapticSegment.off(none),
        HapticSegment.on(short),
      ],
      const [HapticSegment.on(long)],
    ),
    (
      'pulses of two strengths stay two',
      const [
        HapticSegment.on(short),
        HapticSegment.on(short, strength: 0.5),
        HapticSegment.on(short, strength: 0.5),
      ],
      const [HapticSegment.on(short), HapticSegment.on(long, strength: 0.5)],
    ),
    (
      'a wait at the start stays, one at the end goes',
      const [
        HapticSegment.off(short),
        HapticSegment.on(short),
        HapticSegment.off(short),
        HapticSegment.off(short),
      ],
      const [HapticSegment.off(short), HapticSegment.on(short)],
    ),
    (
      'only waits are nothing',
      const [HapticSegment.off(short), HapticSegment.on(none)],
      const <HapticSegment>[],
    ),
    (
      'a length below nothing is none',
      const [HapticSegment.on(Duration(milliseconds: -5))],
      const <HapticSegment>[],
    ),
    ('nothing is nothing', const <HapticSegment>[], const <HapticSegment>[]),
  ]) {
    test(what, () => expect(of(segments).steps, steps));
  }

  test('two of the same are equal, of another kind or strength not', () {
    final pattern = of([const HapticSegment.on(short, strength: 0.5)]);
    expect(pattern, of([const HapticSegment.on(short, strength: 0.5)]));
    expect(pattern, isNot(of([const HapticSegment.on(short)])));
    expect(
      pattern,
      isNot(HapticPattern(pattern.segments, nearest: HapticKind.heavy)),
    );
  });
}
