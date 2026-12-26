import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues/testing.dart';

import '../support/test_samples.dart';

const _tick = SampleSource.asset('tick.wav');

void main() {
  test('what a play is for reaches the output', () async {
    final output = _Output();
    final hands = DecodedSampleHands(
      output,
      assets: TestAssets({'tick.wav': TestSamples.wav()}),
    );
    await hands.load(_tick);
    hands.play(_tick, volume: 0);
    for (final use in SampleUse.values) {
      hands.play(_tick, volume: 0, use: use);
    }
    expect(output.uses, [SampleUse.feedback, ...SampleUse.values]);
    await hands.dispose();
  });

  test('any output may stand under a ringer, which goes with it', () async {
    final ringer = FakeDeviceRinger();
    final hands = DecodedSampleHands(_Output(), ringer: ringer);
    expect(hands.ringer, RingerMode.normal);
    expect(hands.isQuiet, isFalse);
    ringer
      ..mode = RingerMode.vibrate
      ..isQuiet = true;
    expect(hands.ringer, RingerMode.vibrate);
    expect(hands.isQuiet, isTrue);
    await hands.dispose();
    await hands.dispose();
    expect(ringer.isDisposed, isTrue);
  });

  test('without one it rings and nothing is quiet', () async {
    final hands = DecodedSampleHands(_Output());
    expect(hands.ringer, RingerMode.normal);
    expect(hands.isQuiet, isFalse);
    await hands.dispose();
  });
}

final class _Output implements SampleOutput<Uint8List> {
  final List<SampleUse> uses = [];

  @override
  Future<Uint8List?> decode(Uint8List file) async => file;

  @override
  SampleVoice play(
    Uint8List sample, {
    required double volume,
    SampleUse use = SampleUse.feedback,
  }) {
    uses.add(use);
    return const SampleVoice.silent();
  }

  @override
  void release(Uint8List sample) {}

  @override
  Future<void> dispose() async {}
}
