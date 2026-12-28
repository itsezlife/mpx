import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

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

  test(
    'S-152 (R-37, R-50) the toggle of a preview is the session\'s',
    () async {
      final session = FakeRecordSession()..start('owner');
      addTearDown(session.dispose);
      const toggle = RecordIntent.togglePreview();
      expect(toggle.isForControl, isFalse);
      bool isPlaying() => switch (session.phase.value) {
        RecordPhase$Preview(:final playback?) => playback.isPlaying,
        _ => false,
      };
      await pumpEventQueue();
      session
        ..record(const Duration(seconds: 3))
        ..stopToPreview();
      expect(toggle.applyTo(session, ownerKey: 'owner'), isTrue);
      expect(isPlaying(), isTrue);
      toggle.applyTo(session, ownerKey: 'owner');
      expect(isPlaying(), isFalse);
    },
  );

  test('(R-56) recording on after a cut asks once on a phone', () {
    int? asks(SoundPlatform platform) =>
        RecordSkinPolicies.of(platform).hints[RecordHint.trim];
    expect(asks(SoundPlatform.android), 1);
    expect(asks(SoundPlatform.ios), 1);
    for (final platform in [SoundPlatform.desktop, SoundPlatform.web]) {
      expect(
        RecordSkinPolicies.of(platform).shows(RecordHint.trim, shown: 0),
        isFalse,
      );
    }
  });

  test('a turned picture stands upright', () {
    const picture = RecordPicture(
      textureId: 1,
      size: MediaDimensions(640, 480),
      quarterTurns: 1,
    );
    expect(picture.uprightSize, const MediaDimensions(480, 640));
  });

  test('a starting recording differs by its step and by its camera', () {
    const checking = RecordPhase.starting(
      ownerKey: 'owner',
      kind: RecordKind.round,
    );
    const asking = RecordPhase$Starting(
      ownerKey: 'owner',
      kind: RecordKind.round,
      step: RecordStartStep.asking,
    );
    expect((checking as RecordPhase$Starting).step, RecordStartStep.checking);
    expect(checking.camera, isNull);
    expect(asking, isNot(checking));
    const camera = RecordCamera(canSwitch: true);
    final described = asking.copyWith(camera: camera);
    expect(described, isNot(asking));
    expect(described.step, RecordStartStep.asking);
    expect(
      described.copyWith(step: RecordStartStep.opening),
      const RecordPhase.starting(
        ownerKey: 'owner',
        kind: RecordKind.round,
        step: RecordStartStep.opening,
        camera: camera,
      ),
    );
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
