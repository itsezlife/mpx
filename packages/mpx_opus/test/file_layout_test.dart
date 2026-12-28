import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/mpx_opus.dart';

import 'ogg_pages.dart';

const int _second = OggOpusCodec.sampleRate;
const int _packet = OggOpusCodec.packetLength;

Float32List _voice(int length) => Float32List.fromList([
  for (var i = 0; i < length; i++)
    .4 * math.sin(i / 25) * math.sin(i / 3000) + .1 * math.sin(i / 7),
]);

void main() {
  final codec = LibopusCodec();

  Future<Uint8List> encode(
    Float32List samples, {
    int bitrate = 32000,
    Duration page = const Duration(seconds: 1),
    int? pauseAt,
  }) async {
    final encoder = await codec.startEncoder(
      OggOpusSettings(bitrate: bitrate, pageDuration: page),
    );
    final file = BytesBuilder();
    if (pauseAt != null) {
      file
        ..add(await encoder.add(Float32List.sublistView(samples, 0, pauseAt)))
        ..add(await encoder.flush());
    }
    file
      ..add(await encoder.add(Float32List.sublistView(samples, pauseAt ?? 0)))
      ..add(await encoder.finish());
    return file.takeBytes();
  }

  test('a head, tags, then a page a second of 20 ms packets', () async {
    const length = _second * 3 + 12345;
    final pages = OggPage.read(await encode(_voice(length)));

    final [head, tags, ...sound] = pages;
    expect(head.flags, OggPage.first);
    final headPacket = head.packets.single;
    expect(headPacket, hasLength(19));
    expect(String.fromCharCodes(headPacket, 0, 8), 'OpusHead');
    expect(headPacket[8], 1, reason: 'version');
    expect(headPacket[9], 1, reason: 'channels');
    final fields = ByteData.sublistView(headPacket);
    final preSkip = fields.getUint16(10, Endian.little);
    expect(preSkip, 312);
    expect(fields.getUint32(12, Endian.little), _second);
    expect(fields.getInt16(16, Endian.little), 0, reason: 'gain');
    expect(headPacket[18], 0, reason: 'mapping');

    final tagsPacket = tags.packets.single;
    expect(tags.flags, 0);
    expect(String.fromCharCodes(tagsPacket, 0, 8), 'OpusTags');
    final vendor = ByteData.sublistView(tagsPacket).getUint32(8, Endian.little);
    expect(
      String.fromCharCodes(tagsPacket, 12, 12 + vendor),
      startsWith('libopus'),
    );
    expect(tagsPacket.sublist(12 + vendor), [0, 0, 0, 0], reason: 'comments');

    expect([head.granule, tags.granule], [0, 0]);
    expect(sound.map((page) => page.packets.length).take(3), [50, 50, 50]);
    expect(sound.map((page) => page.granule), [
      _second,
      _second * 2,
      _second * 3,
      length + preSkip,
    ]);
    expect(sound.map((page) => page.flags), [0, 0, 0, OggPage.last]);
    expect(pages.map((page) => page.sequence), [0, 1, 2, 3, 4, 5]);
    expect(pages.map((page) => page.serial).toSet(), hasLength(1));
    // The last packet holds the end of the sound, not silence alone.
    final packets = sound.fold(0, (sum, page) => sum + page.packets.length);
    expect(packets, (length + preSkip + _packet - 1) ~/ _packet);
  });

  test('a pause ends a page early and the stream stays one', () async {
    const pause = _second + _packet * 10 + 100;
    final pages = OggPage.read(
      await encode(_voice(_second * 3), pauseAt: pause),
    );
    final packets = pages.skip(2).map((page) => page.packets.length);
    expect(packets.take(3), [50, 10, 50]);
    expect(pages.map((page) => page.serial).toSet(), hasLength(1));
    expect(pages.where((page) => page.flags & OggPage.last != 0), [pages.last]);
  });

  test('a page holds what the settings say, one packet at least', () async {
    final sound = _voice(_second);
    for (final (page, packets) in [
      (Duration.zero, 1),
      (const Duration(milliseconds: 20), 1),
      (const Duration(milliseconds: 100), 5),
    ]) {
      final pages = OggPage.read(await encode(sound, page: page));
      expect(pages[2].packets, hasLength(packets));
      expect(pages[3].packets, hasLength(packets));
    }
  });

  test('a page is never fuller than it can be', () async {
    final noise = math.Random(1);
    final loud = Float32List.fromList([
      for (var i = 0; i < _second * 2; i++) noise.nextDouble() * 2 - 1,
    ]);
    final file = await encode(
      loud,
      bitrate: 510000,
      page: const Duration(minutes: 5),
    );
    // Reading fails on a packet split between pages.
    final pages = OggPage.read(file);
    expect(pages.length, greaterThan(4));
    final decoder = await codec.openDecoder(file);
    expect(decoder.length, loud.length);
    await decoder.close();
  });

  test('the bitrate is what was asked, about', () async {
    final sound = _voice(_second * 10);
    for (final bitrate in [16000, 30720, 64000]) {
      final file = await encode(sound, bitrate: bitrate);
      expect(
        file.length * 8 / 10,
        inInclusiveRange(bitrate * .6, bitrate * 1.35),
        reason: '$bitrate',
      );
    }
  });

  test('voice and audio are tuned apart', () async {
    final sound = _voice(_second);
    Future<Uint8List> tuned(OggOpusTuning tuning) async {
      final encoder = await codec.startEncoder(
        OggOpusSettings(bitrate: 16000, tuning: tuning),
      );
      await encoder.add(Float32List.sublistView(sound, 0, _second - 1));
      return encoder.finish();
    }

    final voice = await tuned(OggOpusTuning.voice);
    final audio = await tuned(OggOpusTuning.audio);
    expect(voice, isNot(audio));
  });
}
