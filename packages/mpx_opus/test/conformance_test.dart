import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/mpx_opus.dart';

import 'conformance_file.dart';
import 'ogg_pages.dart';

const int _second = OggOpusCodec.sampleRate;

/// The files of this package's own writer, kept so a change to what it writes,
/// or to how it reads what was written before, shows. `--update-goldens`
/// writes them again.
const String _written = 'test/files/written';

/// Speech-like: words of rising loudness with rests between.
Float32List _speech(int length) => Float32List.fromList([
  for (var i = 0; i < length; i++)
    (i % 24000 < 17000 ? .15 + .1 * (i ~/ 24000 % 8) : 0) *
        math.sin(math.pi * (i % 24000) / 17000) *
        (math.sin(i / 40) + .5 * math.sin(i / 13)) /
        1.5,
]);

void main() {
  final codec = LibopusCodec();
  final sound = _speech(_second * 5 + 4321);

  Future<Uint8List> encode({int? pauseAt}) async {
    final encoder = await codec.startEncoder(
      const OggOpusSettings(bitrate: 32000),
    );
    final file = BytesBuilder();
    if (pauseAt != null) {
      file
        ..add(await encoder.add(Float32List.sublistView(sound, 0, pauseAt)))
        ..add(await encoder.flush());
    }
    file
      ..add(await encoder.add(Float32List.sublistView(sound, pauseAt ?? 0)))
      ..add(await encoder.finish());
    return file.takeBytes();
  }

  Uint8List stored(String name) => File('$_written/$name').readAsBytesSync();

  Future<void> update(String name, Uint8List bytes) async {
    final decoder = await codec.openDecoder(bytes);
    final milliseconds = decoder.length * 1000 ~/ _second;
    await decoder.close();
    File('$_written/$name').writeAsBytesSync(bytes);
    File('$_written/${name.replaceAll('.ogg', '.json')}').writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert({'durationMs': milliseconds, 'waveform': base64Encode(const AudioWaveformCodec().encode(await codec.waveformOf(bytes))), 'peakTolerance': 1})}\n',
    );
  }

  /// What a file says apart from its sound and its number.
  List<Object> layout(Uint8List file) => [
    for (final page in OggPage.read(file))
      (page.flags, page.granule, page.sequence, page.packets.length),
  ];

  for (final (name, pauseAt) in [
    ('take.ogg', null),
    ('paused.ogg', _second * 2 + 500),
  ]) {
    test('$name is written as it was', () async {
      final file = await encode(pauseAt: pauseAt);
      if (autoUpdateGoldenFiles) await update(name, file);
      final before = stored(name);
      expect(layout(file), layout(before));
      // The head and the tags byte for byte; the sound's bytes may differ
      // between processors.
      for (final page in [0, 1]) {
        expect(
          OggPage.read(file)[page].packets,
          OggPage.read(before)[page].packets,
        );
      }
    });
  }

  for (final (name, edit) in [
    (
      'cropped.ogg',
      () => codec.crop(
        stored('take.ogg'),
        start: _second + 4000,
        end: _second * 4 + 77,
      ),
    ),
    (
      'joined.ogg',
      () => codec.join([stored('cropped.ogg'), stored('paused.ogg')]),
    ),
  ]) {
    test('$name is made as it was, to the byte', () async {
      final file = await edit();
      if (autoUpdateGoldenFiles) await update(name, file);
      final [made, before] = [
        for (final bytes in [file, stored(name)])
          OggPage.write([
            for (final page in OggPage.read(bytes)) page.copyWith(serial: 0),
          ]),
      ];
      expect(made, before);
    });
  }

  group('read:', () {
    for (final file in ConformanceFile.inDirectory(Directory(_written))) {
      test('written/${file.name}', () => file.expectReadBy(codec));
    }

    final references = [
      Directory('test/files/reference'),
      if (Platform.environment['MPX_OPUS_REFERENCE_FILES'] case final path?)
        Directory(path),
    ].expand(ConformanceFile.inDirectory).toList();
    for (final file in references) {
      test('reference/${file.name}', () => file.expectReadBy(codec));
    }
    test(
      'files other applications recorded',
      () {},
      skip: references.isEmpty
          ? 'none here yet: test/files/reference/README.md'
          : null,
    );
  });
}
