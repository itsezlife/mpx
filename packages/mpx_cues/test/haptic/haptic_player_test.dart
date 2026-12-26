import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues/testing.dart';

void main() {
  group(
    'FakeHapticPlayer',
    () => HapticPlayerContract.run(FakeHapticPlayer.new),
  );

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
