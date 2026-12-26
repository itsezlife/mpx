import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

void main() {
  test('a hint is shown as often as the policy says (V-55)', () {
    const policy = RecordSkinPolicy(
      hints: {RecordHint.lock: 3, RecordHint.hold: null},
    );
    expect(policy.shows(RecordHint.lock, shown: 2), isTrue);
    expect(policy.shows(RecordHint.lock, shown: 3), isFalse);
    expect(policy.shows(RecordHint.hold, shown: 99), isTrue);
    expect(policy.shows(RecordHint.trim, shown: 0), isFalse);
  });

  test('a turned picture stands upright', () {
    const picture = RecordPicture(
      textureId: 1,
      size: MediaDimensions(640, 480),
      quarterTurns: 1,
    );
    expect(picture.uprightSize, const MediaDimensions(480, 640));
  });

  test('a take keeps what its trim keeps', () {
    const take = RecordedTake(
      path: 'a',
      kind: RecordKind.voice,
      duration: Duration(seconds: 5),
    );
    expect(take.keptDuration, const Duration(seconds: 5));
    expect(
      take
          .withTrim(
            const RecordTrim(Duration(seconds: 1), Duration(seconds: 3)),
          )
          .keptDuration,
      const Duration(seconds: 2),
    );
  });
}
