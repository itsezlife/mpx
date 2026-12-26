import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues/testing.dart';

import '../support/fake_android_side.dart';

typedef _Figure = ({
  List<(String, double, int)> primitives,
  String predefined,
  List<int> timings,
  List<int> amplitudes,
  int pulse,
});

/// The figure of each kind on each tier (V-47, S-22): primitives (which, how
/// strong, how many milliseconds after the one before), a predefined effect, a
/// waveform, and one pulse in milliseconds.
const _figures = <HapticKind, _Figure>{
  HapticKind.selection: (
    primitives: [('tick', 0.5, 0)],
    predefined: 'tick',
    timings: [1],
    amplitudes: [65],
    pulse: 0,
  ),
  HapticKind.light: (
    primitives: [('click', 0.35, 0)],
    predefined: 'click',
    timings: [7],
    amplitudes: [65],
    pulse: 0,
  ),
  HapticKind.medium: (
    primitives: [('click', 0.7, 0)],
    predefined: 'click',
    timings: [7],
    amplitudes: [145],
    pulse: 70,
  ),
  HapticKind.heavy: (
    primitives: [('click', 1, 0)],
    predefined: 'heavyClick',
    timings: [7],
    amplitudes: [255],
    pulse: 80,
  ),
  HapticKind.soft: (
    primitives: [('lowTick', 0.7, 0)],
    predefined: 'tick',
    timings: [10],
    amplitudes: [175],
    pulse: 55,
  ),
  HapticKind.rigid: (
    primitives: [('tick', 0.9, 0)],
    predefined: 'click',
    timings: [3],
    amplitudes: [225],
    pulse: 50,
  ),
  HapticKind.success: (
    primitives: [('click', 0.7, 0), ('click', 1, 65)],
    predefined: 'doubleClick',
    timings: [14, 65, 14],
    amplitudes: [175, 0, 255],
    pulse: 65,
  ),
  HapticKind.warning: (
    primitives: [('click', 0.9, 0), ('click', 0.7, 65)],
    predefined: 'doubleClick',
    timings: [14, 64, 14],
    amplitudes: [225, 0, 175],
    pulse: 65,
  ),
  HapticKind.error: (
    primitives: [
      ('click', 0.8, 0),
      ('click', 0.8, 50),
      ('click', 1, 50),
      ('click', 0.55, 50),
    ],
    predefined: 'heavyClick',
    timings: [14, 48, 14, 48, 14, 48, 20],
    amplitudes: [200, 0, 200, 0, 255, 0, 145],
    pulse: 65,
  ),
  HapticKind.notification: (
    primitives: [('quickRise', 0.6, 0), ('click', 0.6, 30)],
    predefined: 'click',
    timings: [20],
    amplitudes: [145],
    pulse: 50,
  ),
  HapticKind.longPress: (
    primitives: [('click', 0.8, 0)],
    predefined: 'heavyClick',
    timings: [20],
    amplitudes: [200],
    pulse: 70,
  ),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeAndroidSide side;

  setUp(() => side = FakeAndroidSide());
  tearDown(() => side.dispose());

  HapticPlayerContract.run(AndroidHapticPlayer.new);

  group('without a native side', () {
    setUp(() => side.dispose());
    HapticPlayerContract.run(AndroidHapticPlayer.new);
  });

  Future<Object?> played(HapticPlayer player, HapticKind kind) async {
    player.play(kind);
    await pumpEventQueue();
    return side.argumentsOf('haptic').single;
  }

  test('every kind has a figure', () {
    expect(_figures.keys, HapticKind.values.toSet());
  });

  for (final MapEntry(key: kind, value: row) in _figures.entries) {
    test('V-47: ${kind.name} on every tier', () async {
      expect(await played(AndroidHapticPlayer(), kind), {
        'highest': 'primitives',
        'primitives': [
          for (final (primitive, scale, after) in row.primitives)
            {'primitive': primitive, 'scale': scale, 'after': after},
        ],
        'predefined': row.predefined,
        'timings': row.timings,
        'amplitudes': row.amplitudes,
        'pulse': row.pulse,
      });
    });
  }

  for (final tier in AndroidHapticTier.values) {
    test('no better tier than ${tier.name}, when told so', () async {
      final player = AndroidHapticPlayer(highest: tier);
      final figure = await played(player, HapticKind.heavy);
      expect((figure! as Map)['highest'], tier.name);
    });
  }

  test('a host gives a kind another figure, a part of it left out', () async {
    final player = AndroidHapticPlayer(
      figureOf: (kind) => switch (kind) {
        HapticKind.longPress => const AndroidHapticFigure(
          primitives: [AndroidHapticTouch(AndroidHapticPrimitive.thud)],
          waveform: [
            AndroidHapticStep(Duration(milliseconds: 5)),
            AndroidHapticStep.pause(Duration(milliseconds: 9)),
          ],
        ),
        _ => AndroidHapticPlayer.standardFigureOf(kind),
      },
    );
    expect(await played(player, HapticKind.longPress), {
      'highest': 'primitives',
      'primitives': [
        {'primitive': 'thud', 'scale': 1.0, 'after': 0},
      ],
      'predefined': null,
      'timings': [5, 9],
      'amplitudes': [255, 0],
      'pulse': 0,
    });
  });

  test('a hint costs nothing', () async {
    AndroidHapticPlayer().prepare(HapticKind.light);
    await pumpEventQueue();
    expect(side.calls, isEmpty);
  });

  test('Android has a player, which plays on while the microphone records '
      '(S-11 to S-13)', () async {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(PlatformHapticPlayer.forPlatform(), isA<AndroidHapticPlayer>());
    final arbiter = FakeSoundArbiter()
      ..file(const SoundClaim(SoundKind.voiceRecording));
    final player = PlatformHapticPlayer.forPlatform(arbiter: arbiter);
    expect(await played(player, HapticKind.medium), isNotNull);
  });

  test('a host keeps it still while the microphone records', () async {
    final arbiter = FakeSoundArbiter()
      ..file(const SoundClaim(SoundKind.voiceRecording));
    PolicyHapticPlayer(
      arbiter: arbiter,
      player: AndroidHapticPlayer(),
      policy: const HapticPolicy(isStillWhileRecording: true),
    ).play(HapticKind.medium);
    await pumpEventQueue();
    expect(side.argumentsOf('haptic'), isEmpty);
  });
}
