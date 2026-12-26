import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

/// A recorded file with what is known of it, from a sidecar beside it; its
/// form is in `files/reference/README.md`.
final class ConformanceFile {
  const ConformanceFile({
    required this.name,
    required this.bytes,
    required this.duration,
    this.tolerance = const Duration(milliseconds: 1),
    this.waveform,
    this.peakTolerance = 3,
    this.isWaveformBroken = false,
  });

  /// Reads the file at [path], which ends in `.ogg`, and its sidecar.
  factory ConformanceFile.read(String path) {
    final sidecar = File('${path.substring(0, path.length - 4)}.json');
    final json = jsonDecode(sidecar.readAsStringSync());
    if (json is! Map<String, Object?>) {
      throw FormatException('Not an object', sidecar.path);
    }
    T? value<T extends Object>(String key) => switch (json[key]) {
      null => null,
      final T value => value,
      _ => throw FormatException('"$key" is not a $T', sidecar.path),
    };
    return ConformanceFile(
      name: path.split(RegExp(r'[/\\]')).last,
      bytes: File(path).readAsBytesSync(),
      duration: Duration(
        milliseconds:
            value<int>('durationMs') ??
            (throw FormatException('No "durationMs"', sidecar.path)),
      ),
      tolerance: Duration(milliseconds: value<int>('toleranceMs') ?? 1),
      waveform: switch (value<String>('waveform')) {
        final packed? => base64Decode(packed),
        null => null,
      },
      peakTolerance: value<int>('peakTolerance') ?? 3,
      isWaveformBroken: value<bool>('isWaveformBroken') ?? false,
    );
  }

  /// Every file with a sidecar in [directory], by name.
  static List<ConformanceFile> inDirectory(Directory directory) => [
    if (directory.existsSync())
      for (final path in [
        for (final file in directory.listSync(recursive: true))
          if (file.path.endsWith('.ogg')) file.path,
      ]..sort())
        ConformanceFile.read(path),
  ];

  final String name;
  final Uint8List bytes;
  final Duration duration;
  final Duration tolerance;

  /// The waveform stored with it, packed.
  final Uint8List? waveform;
  final int peakTolerance;
  final bool isWaveformBroken;

  /// Expects [codec] to read it as it is, and to cut and join it.
  Future<void> expectReadBy(OggOpusCodec codec) async {
    final decoder = await codec.openDecoder(bytes);
    final length = decoder.length;
    final channels = decoder.channels;
    final samples = await decoder.read(length);
    await decoder.close();
    expect(samples, hasLength(length * channels));
    expect(samples, everyElement(inInclusiveRange(-1, 1)));
    expect(
      length * 1000 / OggOpusCodec.sampleRate,
      closeTo(duration.inMilliseconds, tolerance.inMilliseconds),
      reason: 'its length in milliseconds',
    );

    if (waveform case final packed?) {
      const form = AudioWaveformCodec();
      final stored = form.decode(packed);
      expect(form.encode(stored), packed, reason: 'read as it came');
      if (!isWaveformBroken) {
        final made = await codec.waveformOf(bytes, length: stored.peaks.length);
        for (final (i, peak) in made.peaks.indexed) {
          expect(
            peak,
            closeTo(stored.peaks[i], peakTolerance),
            reason: 'peak $i',
          );
        }
      }
    }

    final start = length ~/ 3 + 7;
    final end = length * 2 ~/ 3;
    final cut = await codec.openDecoder(
      await codec.crop(bytes, start: start, end: end),
    );
    expect(cut.length, end - start, reason: 'a crop');
    final heard = await cut.read(cut.length);
    await cut.close();
    // Past where a decoder that begins in the middle settles.
    for (var i = 9600 * channels; i < heard.length; i++) {
      expect(
        heard[i],
        closeTo(samples[start * channels + i], .01),
        reason: 'a crop, at $i',
      );
    }

    final joined = await codec.openDecoder(await codec.join([bytes, bytes]));
    expect(
      joined.length,
      inInclusiveRange(
        length * 2,
        // Two packets, as long as a packet can be.
        length * 2 + 2 * math.max(OggOpusCodec.packetLength, 5760),
      ),
      reason: 'joined with itself',
    );
    await joined.close();
  }
}
