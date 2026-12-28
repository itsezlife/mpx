import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues/testing.dart';

import '../support/fake_apple_side.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeAppleSide side;

  setUp(() => side = FakeAppleSide());
  tearDown(() => side.dispose());

  HapticPlayerContract.run(AppleHapticPlayer.new);

  group('without a native side', () {
    setUp(() => side.dispose());
    HapticPlayerContract.run(AppleHapticPlayer.new);
  });

  const impacts = {
    HapticKind.light: 'light',
    HapticKind.medium: 'medium',
    HapticKind.heavy: 'heavy',
    HapticKind.soft: 'soft',
    HapticKind.rigid: 'rigid',
    HapticKind.longPress: 'medium',
  };
  const others = {
    HapticKind.selection: 'selection',
    HapticKind.success: 'success',
    HapticKind.warning: 'warning',
    HapticKind.error: 'error',
  };
  for (final MapEntry(key: kind, value: generator) in {
    ...impacts,
    ...others,
  }.entries) {
    test("${kind.name} is the system's $generator (V-47)", () async {
      AppleHapticPlayer().play(kind);
      await pumpEventQueue();
      expect(side.argumentsOf('haptic').single, [
        {'touch': generator, 'intensity': 1.0, 'after': 0},
      ]);
    });
  }

  test('a notice is a soft touch and a light one', () async {
    AppleHapticPlayer().play(HapticKind.notification);
    await pumpEventQueue();
    expect(side.argumentsOf('haptic').single, [
      {'touch': 'soft', 'intensity': 0.6, 'after': 0},
      {'touch': 'light', 'intensity': 0.6, 'after': 80000},
    ]);
  });

  test('a hint names what will be needed, once each', () async {
    AppleHapticPlayer(
      figureOf: (_) => const [
        AppleHapticTouch(AppleHaptic.soft),
        AppleHapticTouch(AppleHaptic.soft, after: Duration(seconds: 1)),
        AppleHapticTouch(AppleHaptic.rigid),
      ],
    ).prepare(HapticKind.light);
    await pumpEventQueue();
    expect(side.argumentsOf('prepareHaptic').single, ['soft', 'rigid']);
    expect(side.argumentsOf('haptic'), isEmpty);
  });

  test('a host gives a kind another figure', () async {
    AppleHapticPlayer(
      figureOf: (kind) => switch (kind) {
        HapticKind.longPress => const [
          AppleHapticTouch(AppleHaptic.heavy, intensity: 0.5),
        ],
        _ => AppleHapticPlayer.standardFigureOf(kind),
      },
    ).play(HapticKind.longPress);
    await pumpEventQueue();
    expect(side.argumentsOf('haptic').single, [
      {'touch': 'heavy', 'intensity': 0.5, 'after': 0},
    ]);
  });

  const pattern = HapticPattern([
    HapticSegment.on(Duration(milliseconds: 200)),
    HapticSegment.off(Duration(milliseconds: 100)),
    HapticSegment.on(Duration(milliseconds: 200)),
  ], nearest: HapticKind.heavy);

  test('a pattern is felt as the kind nearest to it', () async {
    final player = AppleHapticPlayer();
    expect(player.patternSupport, HapticPatternSupport.nearest);
    player.playPattern(pattern);
    await pumpEventQueue();
    expect(side.argumentsOf('haptic').single, [
      {'touch': 'heavy', 'intensity': 1.0, 'after': 0},
    ]);
  });

  test("by the host's own figure of the kind", () async {
    AppleHapticPlayer(
      figureOf: (_) => const [AppleHapticTouch(AppleHaptic.rigid)],
    ).playPattern(pattern);
    await pumpEventQueue();
    expect(side.argumentsOf('haptic').single, [
      {'touch': 'rigid', 'intensity': 1.0, 'after': 0},
    ]);
  });

  test('a pattern that is never on is nothing', () async {
    AppleHapticPlayer().playPattern(
      const HapticPattern([], nearest: HapticKind.heavy),
    );
    await pumpEventQueue();
    expect(side.calls, isEmpty);
  });

  test('a host gives patterns touches of their own', () async {
    AppleHapticPlayer(
      patternFigureOf: (pattern) => [
        for (final (i, step) in pattern.steps.indexed)
          if (step.isOn)
            AppleHapticTouch(
              AppleHaptic.soft,
              after: Duration(milliseconds: i * 10),
            ),
      ],
    ).playPattern(pattern);
    await pumpEventQueue();
    expect(side.argumentsOf('haptic').single, [
      {'touch': 'soft', 'intensity': 1.0, 'after': 0},
      {'touch': 'soft', 'intensity': 1.0, 'after': 20000},
    ]);
  });

  test('iOS has a player, a Mac one that does nothing (V-47)', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(PlatformHapticPlayer.forPlatform(), isA<AppleHapticPlayer>());
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    expect(PlatformHapticPlayer.forPlatform(), isA<NoHapticPlayer>());
  });

  test('with an arbiter the player of iOS is still while the microphone '
      'records', () async {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final arbiter = FakeSoundArbiter();
    final player = PlatformHapticPlayer.forPlatform(arbiter: arbiter);
    final recording = arbiter.file(const SoundClaim(SoundKind.voiceRecording));
    player.play(HapticKind.light);
    await pumpEventQueue();
    expect(side.argumentsOf('haptic'), isEmpty);
    recording.dispose();
    player.play(HapticKind.light);
    await pumpEventQueue();
    expect(side.argumentsOf('haptic'), hasLength(1));
  });
}
