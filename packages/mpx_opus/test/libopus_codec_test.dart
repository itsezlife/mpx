import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/mpx_opus.dart';

const int _second = OggOpusCodec.sampleRate;

void main() {
  final codec = LibopusCodec();

  test('a block may be used again as soon as it was given', () async {
    final block = Float32List(4800)..fillRange(0, 4800, 0);
    final encoder = await codec.startEncoder(
      const OggOpusSettings(bitrate: 32000),
    );
    final file = BytesBuilder();
    final calls = <Future<Uint8List>>[];
    for (var i = 0; i < 10; i++) {
      calls.add(encoder.add(block));
    }
    // Noise written over it after the last call must not be heard.
    final random = math.Random(2);
    for (var i = 0; i < block.length; i++) {
      block[i] = random.nextDouble();
    }
    (await Future.wait(calls)).forEach(file.add);
    file.add(await encoder.finish());
    final decoder = await codec.openDecoder(file.takeBytes());
    final heard = await decoder.read(_second);
    expect(heard, hasLength(48000));
    expect(heard, everyElement(closeTo(0, .001)));
    await decoder.close();
  });

  testWidgets('a short block needs no other isolate, so it is served under '
      'a test clock', (tester) async {
    final encoder = await codec.startEncoder(
      const OggOpusSettings(bitrate: 32000),
    );
    await encoder.add(Float32List(960));
    expect(await encoder.finish(), isNotEmpty);
  });

  test('what works on whole files says it is not there yet', () async {
    for (final call in <Future<Object?> Function()>[
      () => codec.waveformOf(Uint8List(0)),
      () => codec.crop(Uint8List(0), start: 0, end: 1),
      () => codec.join([Uint8List(0)]),
    ]) {
      await expectLater(
        call(),
        throwsA(
          isA<OggOpusFailed>().having(
            (error) => error.code,
            'code',
            OggOpusFailed.unsupported,
          ),
        ),
      );
    }
  });
}
