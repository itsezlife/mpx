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

  test('the fake tells what was played and announced', () {
    final player = FakeHapticPlayer()
      ..prepare(HapticKind.selection)
      ..play(HapticKind.heavy);
    expect(player.prepared, [HapticKind.selection]);
    expect(player.played, [HapticKind.heavy]);
  });
}
