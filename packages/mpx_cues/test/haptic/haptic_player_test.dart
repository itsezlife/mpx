import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues/testing.dart';

void main() {
  group(
    'FakeHapticPlayer',
    () => HapticPlayerContract.run(FakeHapticPlayer.new),
  );

  group('NoHapticPlayer', () => HapticPlayerContract.run(NoHapticPlayer.new));

  test('a platform without haptics has a player that does nothing', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
      debugDefaultTargetPlatformOverride = platform;
      expect(PlatformHapticPlayer.forPlatform(), isA<NoHapticPlayer>());
    }
  });

  test('the set of kinds is the eleven', () {
    expect(HapticKind.values, hasLength(11));
  });

  const pattern = HapticPattern([
    HapticSegment.on(Duration(seconds: 1)),
  ], nearest: HapticKind.notification);

  test('without haptics a pattern is nothing', () {
    expect(const NoHapticPlayer().patternSupport, HapticPatternSupport.none);
  });

  test('the fake writes a pattern down, one that is never on not', () {
    final player = FakeHapticPlayer()
      ..playPattern(pattern)
      ..playPattern(const HapticPattern([], nearest: HapticKind.light));
    expect(player.patternSupport, HapticPatternSupport.timed);
    expect(player.playedPatterns, [pattern]);
    expect(player.played, isEmpty);
  });

  test('a fake that takes no patterns plays the nearest kind', () {
    final player = FakeHapticPlayer(
      patternSupport: HapticPatternSupport.nearest,
    )..playPattern(pattern);
    expect(player.playedPatterns, isEmpty);
    expect(player.played, [HapticKind.notification]);
  });

  test('a fake without haptics plays nothing of a pattern', () {
    final player = FakeHapticPlayer(patternSupport: HapticPatternSupport.none)
      ..playPattern(pattern);
    expect(player.playedPatterns, isEmpty);
    expect(player.played, isEmpty);
  });

  test('the fake tells what was played and announced', () {
    final player = FakeHapticPlayer()
      ..prepare(HapticKind.selection)
      ..play(HapticKind.heavy);
    expect(player.prepared, [HapticKind.selection]);
    expect(player.played, [HapticKind.heavy]);
  });
}
