import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/mpx_opus.dart';

import 'ogg_pages.dart';

const int _second = OggOpusCodec.sampleRate;
const int _packet = OggOpusCodec.packetLength;

/// What a decoder needs to hear before a sample.
const int _preRoll = 3840;

/// A sound no stretch of which is like another.
Float32List _voice(int length, {int from = 0}) => Float32List.fromList([
  for (var i = from; i < from + length; i++)
    .4 * (.6 + .4 * math.sin(i / 7000)) * math.sin(i * (.03 + i / 5e7)),
]);

List<Uint8List> _packets(List<OggPage> pages) => [
  for (final page in pages.skip(2)) ...page.packets,
];

int _preSkip(List<OggPage> pages) => ByteData.sublistView(
  pages.first.packets.single,
).getUint16(10, Endian.little);

void main() {
  final codec = LibopusCodec();

  Future<Uint8List> encode(Float32List samples, {int? pauseAt}) async {
    final encoder = await codec.startEncoder(
      const OggOpusSettings(bitrate: 32000),
    );
    return Uint8List.fromList([
      if (pauseAt != null) ...[
        ...await encoder.add(Float32List.sublistView(samples, 0, pauseAt)),
        ...await encoder.flush(),
      ],
      ...await encoder.add(Float32List.sublistView(samples, pauseAt ?? 0)),
      ...await encoder.finish(),
    ]);
  }

  Future<Float32List> decode(Uint8List file, {int from = 0, int? count}) async {
    final decoder = await codec.openDecoder(file);
    if (from > 0) await decoder.seek(from);
    final samples = await decoder.read(count ?? decoder.length);
    await decoder.close();
    return samples;
  }

  /// Expects one valid stream: pages in order, each saying where its last
  /// packet ends, and the last one where the sound does.
  List<OggPage> expectOneStream(Uint8List file, {required int length}) {
    final pages = OggPage.read(file);
    expect(pages.map((page) => page.serial).toSet(), hasLength(1));
    expect(pages.map((page) => page.sequence), [
      for (var i = 0; i < pages.length; i++) i,
    ]);
    expect(pages.map((page) => page.flags), [
      OggPage.first,
      for (var i = 2; i < pages.length; i++) 0,
      OggPage.last,
    ]);
    var at = 0;
    for (final page in pages.skip(2).take(pages.length - 3)) {
      at += page.packets.length * _packet;
      expect(page.granule, at);
      expect(page.packets.length, lessThanOrEqualTo(50));
    }
    expect(pages.last.granule, _preSkip(pages) + length);
    expect(
      pages.last.granule,
      inInclusiveRange(
        at + (pages.last.packets.length - 1) * _packet + 1,
        at + pages.last.packets.length * _packet,
      ),
    );
    return pages;
  }

  group('a crop', () {
    late Uint8List file;
    late List<OggPage> source;

    setUpAll(() async {
      file = await encode(_voice(_second * 5 + 321));
      source = OggPage.read(file);
    });

    for (final (name, start, end) in [
      ('of the beginning', 0, _second),
      ('near the beginning', 700, _second * 2),
      ('of the middle', _second + 123, _second * 3 + 77),
      ('on the bounds of packets', _packet * 60, _packet * 90),
      ('of one sample', _second * 2, _second * 2 + 1),
      ('up to the end', _second * 4 + 1, _second * 5 + 321),
      ('of all', 0, _second * 5 + 321),
    ]) {
      test('$name copies its packets and is exact', () async {
        final cut = await codec.crop(file, start: start, end: end);
        final pages = expectOneStream(cut, length: end - start);

        // The packets are those of the file, in their order, none more than a
        // decoder has to hear and the end calls for.
        final all = _packets(source);
        final kept = _packets(pages);
        final from = start + 312;
        final first = math.max(from - _preRoll, 0) ~/ _packet;
        final last = (end + 312 - 1) ~/ _packet;
        expect(kept, all.sublist(first, last + 1));
        expect(_preSkip(pages), from - first * _packet);

        // What it gives is what the file gives from there, bit for bit.
        final heard = await decode(cut);
        expect(heard, hasLength(end - start));
        expect(heard, await decode(file, from: start, count: end - start));
      });
    }

    test('keeps the head and the tags of the file', () async {
      final cut = OggPage.read(await codec.crop(file, start: 0, end: 5000));
      expect(cut.first.packets, source.first.packets);
      expect(cut[1].packets, source[1].packets);
      expect(cut.first.serial, isNot(source.first.serial));
    });

    test('of a crop does not grow', () async {
      var cut = file;
      var from = 0;
      for (var i = 0; i < 5; i++) {
        cut = await codec.crop(cut, start: 5000, end: _second * 6);
        from += 5000;
        final pages = expectOneStream(
          cut,
          length: source.last.granule - 312 - from,
        );
        expect(_preSkip(pages), lessThan(_preRoll + _packet));
      }
      expect(await decode(cut), await decode(file, from: from));
    });

    test('takes tags of any size with it, but not what pads them', () async {
      final tags = Uint8List.fromList([
        ...'OpusTags'.codeUnits,
        3, 0, 0, 0, ...'abc'.codeUnits, //
        1, 0, 0, 0, //
        0x20, 0x4E, 0, 0, ...'TITLE='.codeUnits, ...List.filled(19994, 0x78),
      ]);
      final tagged = OggPage.write([
        source.first,
        source[1].copyWith(
          packets: [
            Uint8List.fromList([...tags, ...List.filled(512, 0)]),
          ],
        ),
        ...source.skip(2),
      ]);
      final cut = OggPage.read(await codec.crop(tagged, start: 0, end: 5000));
      expect(cut[1].packets.single, tags);
    });
  });

  group('a paused and resumed take', () {
    test('is one valid stream', () async {
      const length = _second * 3;
      final sound = _voice(length);
      final file = await encode(sound, pauseAt: _second + 100);
      expectOneStream(file, length: length);
      expect(await decode(file), await decode(await encode(sound)));
    });

    test('recorded on after a cut is one valid stream', () async {
      final before = await codec.crop(
        await encode(_voice(_second * 3)),
        start: _second,
        end: _second * 2 + 100,
      );
      final after = await encode(_voice(_second, from: _second * 4));
      final joined = await codec.join([before, after]);

      final [one, two] = [before, after].map(OggPage.read).toList();
      final packets = [..._packets(one), ..._packets(two)];
      // What was kept, to the end of its last packet, and what was added with
      // the skipped beginning of its first.
      final length =
          _packets(one).length * _packet - _preSkip(one) + 312 + _second;
      final pages = expectOneStream(joined, length: length);
      expect(_packets(pages), packets);
      expect(_preSkip(pages), _preSkip(one));
      expect(await decode(joined), hasLength(length));
      expect(length - (_second * 2 + 100), lessThan(_packet * 2));
    });
  });

  group('a join', () {
    test('leaves out what only a decoder heard', () async {
      final file = await encode(_voice(_second * 2));
      final cut = await codec.crop(file, start: _second, end: _second * 2);
      final pages = OggPage.read(await codec.join([file, cut]));
      final all = _packets(OggPage.read(file));
      expect(_packets(pages), [
        ...all,
        ...all.sublist((_second + 312) ~/ _packet),
      ]);
    });

    test('takes files of nothing', () async {
      final empty = await encode(Float32List(0));
      final sound = await encode(_voice(_second));
      expect(await decode(await codec.join([empty, empty])), isEmpty);
      for (final files in [
        [empty, sound],
        [sound, empty],
      ]) {
        expect(
          (await decode(await codec.join(files))).length,
          inInclusiveRange(_second, _second + _packet * 2),
        );
      }
    });

    test('refuses sounds that cannot share a head', () async {
      final mono = await encode(_voice(_second));
      final pages = OggPage.read(mono);
      Uint8List withHead(int at, int value) => OggPage.write([
        pages.first.copyWith(
          packets: [
            Uint8List.fromList(pages.first.packets.single)..[at] = value,
          ],
        ),
        ...pages.skip(1),
      ]);
      for (final other in [withHead(9, 2), withHead(17, 1)]) {
        await expectLater(
          codec.join([mono, other]),
          throwsA(
            isA<OggOpusFailed>().having(
              (error) => error.code,
              'code',
              OggOpusFailed.mismatched,
            ),
          ),
        );
        // Each alone is as good as any.
        expect(await codec.crop(other, start: 0, end: 960), isNotEmpty);
      }
    });

    test('an unreadable file fails it', () async {
      await expectLater(
        codec.join([await encode(_voice(100)), Uint8List(100)]),
        throwsA(
          isA<OggOpusFailed>().having(
            (error) => error.code,
            'code',
            OggOpusFailed.unreadable,
          ),
        ),
      );
    });
  });

  group('files made elsewhere', () {
    late List<OggPage> source;
    late Float32List whole;

    setUpAll(() async {
      final file = await encode(_voice(_second * 4));
      source = OggPage.read(file);
      whole = await decode(file);
    });

    /// Crops [file] and expects what it gives from there.
    Future<void> expectCrops(Uint8List file) async {
      final decoder = await codec.openDecoder(file);
      final length = decoder.length;
      final channels = decoder.channels;
      final heard = await decoder.read(length);
      await decoder.close();
      for (final (start, end) in [
        (0, length),
        (0, length ~/ 3),
        (length ~/ 3 + 11, length * 2 ~/ 3),
        (length ~/ 2, length),
      ]) {
        final cut = await decode(
          await codec.crop(file, start: start, end: end),
        );
        expect(cut, hasLength((end - start) * channels));
        // Past where a decoder settles, the same sound at the same place.
        for (var i = 9600 * channels; i < cut.length; i++) {
          expect(cut[i], closeTo(heard[start * channels + i], .01));
        }
      }
    }

    test('a page for each packet', () async {
      final packets = _packets(source);
      await expectCrops(
        OggPage.write([
          ...source.take(2),
          for (final (i, packet) in packets.indexed)
            source.first.copyWith(
              flags: i + 1 == packets.length ? OggPage.last : 0,
              granule: i + 1 == packets.length
                  ? source.last.granule
                  : (i + 1) * _packet,
              sequence: i + 2,
              packets: [packet],
            ),
        ]),
      );
    });

    test('two channels', () async {
      await expectCrops(
        OggPage.write([
          source.first.copyWith(
            packets: [Uint8List.fromList(source.first.packets.single)..[9] = 2],
          ),
          ...source.skip(1),
        ]),
      );
    });

    test('a time that does not begin at zero', () async {
      await expectCrops(
        OggPage.write([
          ...source.take(2),
          for (final page in source.skip(2))
            page.copyWith(granule: page.granule + 1234567),
        ]),
      );
    });

    test('no last page', () async {
      await expectCrops(
        OggPage.write([
          for (final page in source)
            page.copyWith(flags: page.flags & ~OggPage.last),
        ]),
      );
    });

    test('several streams end to end: a crop keeps each exact, a join makes '
        'one', () async {
      final chained = OggPage.write([
        ...source,
        for (final page in source) page.copyWith(serial: page.serial ^ 5),
      ]);
      final heard = await decode(chained);
      expect(heard, hasLength(_second * 8));
      final cut = await codec.crop(
        chained,
        start: _second * 3,
        end: _second * 5,
      );
      final pages = OggPage.read(cut);
      expect(pages.map((page) => page.serial).toSet(), hasLength(2));
      final part = await decode(cut);
      expect(part, hasLength(_second * 2));
      expect(
        Float32List.sublistView(part, _second),
        Float32List.sublistView(whole, 0, _second),
      );

      final joined = await codec.join([chained]);
      expect(
        OggPage.read(joined).map((page) => page.serial).toSet(),
        hasLength(1),
      );
      expect(
        (await decode(joined)).length,
        inInclusiveRange(_second * 8, _second * 8 + _packet * 2),
      );
    });

    group('with a second missing', () {
      late Uint8List file;
      late Float32List heard;

      setUpAll(() async {
        file = OggPage.write([
          for (final (i, page) in source.indexed)
            if (i != 3) page,
        ]);
        heard = await decode(file);
        expect(heard, hasLength(whole.length));
      });

      for (final (name, start, end) in [
        ('over all', 0, _second * 4),
        ('from before into it', _second ~/ 2, _second * 3 ~/ 2),
        ('from within it', _second * 3 ~/ 2, _second * 3),
        ('from just before its end', _second * 2 - 312 - 50, _second * 3),
        ('all within it', _second + 5000, _second + 9000),
        ('from within it, joined', _second * 3 ~/ 2, _second * 4),
      ]) {
        test('a crop $name keeps the sound in its place', () async {
          var cut = await codec.crop(file, start: start, end: end);
          if (name.endsWith('joined')) cut = await codec.join([cut]);
          // A crop is a whole file, whatever it was made of.
          expect(OggPage.read(cut).last.flags, OggPage.last);
          final part = await decode(cut);
          expect(part, hasLength(end - start));
          for (var i = 0; i < part.length; i++) {
            final at = start + i;
            // Around the hole a decoder settles, each time a little apart.
            if (i < 9600 || (at > _second - 1000 && at < _second * 2 + 9600)) {
              continue;
            }
            expect(part[i], closeTo(whole[at], .01), reason: '$at');
          }
        });
      }
    });
  });

  test('a waveform of a file with two channels takes the louder', () async {
    final sound = _voice(_second * 2);
    final pages = OggPage.read(await encode(sound));
    final stereo = OggPage.write([
      pages.first.copyWith(
        packets: [Uint8List.fromList(pages.first.packets.single)..[9] = 2],
      ),
      ...pages.skip(1),
    ]);
    final mono = await codec.waveformOf(OggPage.write(pages));
    final both = await codec.waveformOf(stereo);
    for (final (i, peak) in both.peaks.indexed) {
      expect(peak, closeTo(mono.peaks[i], 1));
    }
  });
}
