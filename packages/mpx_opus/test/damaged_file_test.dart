import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/mpx_opus.dart';

const int _second = OggOpusCodec.sampleRate;

void main() {
  final codec = LibopusCodec();
  late Uint8List file;

  // A click every half second, on the quarter.
  setUpAll(() async {
    final sound = Float32List(_second * 10);
    for (var at = _second ~/ 4; at < sound.length; at += _second ~/ 2) {
      for (var i = 0; i < 480; i++) {
        sound[at + i] = .8 * math.sin(i / 5);
      }
    }
    final encoder = await codec.startEncoder(
      const OggOpusSettings(bitrate: 32000),
    );
    file = Uint8List.fromList([
      ...await encoder.add(sound),
      ...await encoder.finish(),
    ]);
  });

  test('sound after a lost stretch stays in its place', () async {
    // The bytes of about two seconds in the middle are gone.
    final damaged = Uint8List.fromList(file)
      ..fillRange(file.length * 4 ~/ 10, file.length * 6 ~/ 10, 0);
    final decoder = await codec.openDecoder(damaged);
    expect(decoder.length, _second * 10);
    final samples = await decoder.read(_second * 20);
    expect(samples, hasLength(_second * 10));
    for (final half in [0, 1, 2, 17, 18, 19]) {
      final start = half * _second ~/ 2;
      final loudest = [
        for (var i = 0; i < _second ~/ 2; i++) (samples[start + i].abs(), i),
      ].reduce((a, b) => a.$1 >= b.$1 ? a : b).$2;
      expect(
        loudest,
        inInclusiveRange(_second ~/ 4 - 480, _second ~/ 4 + 960),
        reason: 'click $half',
      );
    }
    await decoder.close();
  });

  test('any damage is refused or read, never worse', () async {
    final random = math.Random(11);
    for (var round = 0; round < 400; round++) {
      final damaged = Uint8List.fromList(file);
      for (var i = 0; i < 1 + round % 20; i++) {
        // Half of it in the head, where what is read decides more.
        final within = random.nextBool() ? 200 : damaged.length;
        damaged[random.nextInt(within)] = random.nextInt(256);
      }
      final length = random.nextInt(4) == 0
          ? random.nextInt(damaged.length)
          : damaged.length;
      try {
        final decoder = await codec.openDecoder(
          Uint8List.sublistView(damaged, 0, length),
        );
        final block = await decoder.read(4000);
        expect(
          block,
          hasLength(math.min(4000, decoder.length) * decoder.channels),
        );
        expect(block, everyElement(inInclusiveRange(-1, 1)));
        await decoder.seek(decoder.length ~/ 2);
        await decoder.read(4000);
        await decoder.close();
        // What a crop gives is a whole file again, as long as was asked.
        final start = decoder.length ~/ 3;
        final end = decoder.length * 3 ~/ 4;
        if (round.isEven || start == end) continue;
        final cut = await codec.openDecoder(
          await codec.crop(
            Uint8List.sublistView(damaged, 0, length),
            start: start,
            end: end,
          ),
        );
        expect(cut.length, end - start);
        await cut.close();
      } on OggOpusFailed catch (_) {
        // Refused, which is as good.
      }
    }
  });
}
