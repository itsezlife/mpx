import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/audio/audio_waveform.dart';
import 'package:mpx_core/src/audio/ogg_opus_codec.dart';

/// What an [OggOpusCodec] contract run needs.
final class OggOpusCodecHarness {
  /// Creates a harness around [codec].
  const OggOpusCodecHarness({
    required this.codec,
    required this.unavailable,
    this.dispose,
  });

  /// The implementation under test, available.
  final OggOpusCodec codec;

  /// The same where it cannot work.
  final OggOpusCodec unavailable;

  /// Releases what the harness made.
  final FutureOr<void> Function()? dispose;
}

/// The contract every [OggOpusCodec] meets: a file is as long as its sound to
/// the sample and sounds like it, however it was cut into blocks, paused or
/// read; and what fails says why.
///
/// It is told by samples only, so it runs where there are no files. What a
/// file looks like inside is the implementation's own tests' matter.
abstract final class OggOpusCodecContract {
  static const int _second = OggOpusCodec.sampleRate;
  static const OggOpusSettings _settings = OggOpusSettings(bitrate: 64000);

  /// Runs writing and reading as a test group. [create] builds a fresh harness
  /// for each test.
  static void run(FutureOr<OggOpusCodecHarness> Function() create) {
    group('OggOpusCodec contract', () {
      late OggOpusCodecHarness harness;
      late OggOpusCodec codec;

      setUp(() async {
        harness = await create();
        codec = harness.codec;
      });
      tearDown(() async => harness.dispose?.call());

      test('a file is as long as its sound, to the sample', () async {
        const packet = OggOpusCodec.packetLength;
        for (final length in [
          1,
          packet - 1,
          packet,
          packet + 1,
          // Around where what the encoder holds back fills one more packet.
          for (var over = 640; over < 660; over++) packet * 3 + over,
          _second,
          _second * 2 + 12345,
        ]) {
          final file = await _encode(codec, [_sound(length)]);
          final decoder = await codec.openDecoder(file);
          expect(decoder.channels, 1);
          expect(decoder.length, length);
          expect(await _readAll(decoder), hasLength(length));
          await decoder.close();
        }
      });

      test('the sound comes back, in its place', () async {
        final sound = _sound(_second * 3);
        _expectSame(await _decode(codec, await _encode(codec, [sound])), sound);
      });

      test('blocks of any size make the same sound', () async {
        final sound = _sound(_second * 2);
        final random = math.Random(5);
        final blocks = <Float32List>[Float32List(0)];
        for (var at = 0; at < sound.length;) {
          final end = math.min(at + 1 + random.nextInt(5000), sound.length);
          blocks.add(Float32List.sublistView(sound, at, end));
          at = end;
        }
        final whole = await _decode(codec, await _encode(codec, [sound]));
        final cut = await _decode(codec, await _encode(codec, blocks));
        expect(cut, hasLength(whole.length));
        _expectSame(cut, whole);
      });

      test('a take of nothing is a file of nothing', () async {
        final file = await _encode(codec, const []);
        final decoder = await codec.openDecoder(file);
        expect(decoder.length, 0);
        expect(await decoder.read(100), isEmpty);
        await decoder.close();
      });

      test('paused, the file so far plays; resumed, nothing is lost', () async {
        final sound = _sound(_second * 3);
        final encoder = await codec.startEncoder(_settings);
        final file = BytesBuilder();
        var from = 0;
        for (final to in [_second + 777, _second * 2 + 5]) {
          file
            ..add(await encoder.add(Float32List.sublistView(sound, from, to)))
            ..add(await encoder.flush());
          from = to;
          final soFar = await _decode(codec, file.toBytes());
          expect(soFar.length, lessThanOrEqualTo(to));
          expect(soFar.length, greaterThan(to - OggOpusCodec.packetLength * 2));
          _expectSame(soFar, sound);
        }
        file
          ..add(await encoder.add(Float32List.sublistView(sound, from)))
          ..add(await encoder.finish());
        final whole = await _decode(codec, file.toBytes());
        expect(whole, hasLength(sound.length));
        _expectSame(whole, sound);
      });

      test('a second pause at once adds nothing', () async {
        final encoder = await codec.startEncoder(_settings);
        await encoder.add(_sound(_second));
        await encoder.flush();
        expect(await encoder.flush(), isEmpty);
        await encoder.close();
      });

      test('calls are served in order without waiting', () async {
        final sound = _sound(_second * 2);
        final encoder = await codec.startEncoder(_settings);
        final parts = await Future.wait([
          for (var at = 0; at < sound.length; at += 4800)
            encoder.add(Float32List.sublistView(sound, at, at + 4800)),
          encoder.finish(),
        ]);
        final decoder = await codec.openDecoder(_joined(parts));
        final (first, _, second) = await (
          decoder.read(1000),
          decoder.seek(_second),
          decoder.read(_second * 2),
        ).wait;
        expect(first, hasLength(1000));
        _expectSame(second, Float32List.sublistView(sound, _second));
        await decoder.close();
      });

      test('two files are written at once', () async {
        final one = await codec.startEncoder(_settings);
        final two = await codec.startEncoder(_settings);
        final sound = _sound(_second);
        final silence = Float32List(_second ~/ 2);
        final ones = [await one.add(sound)];
        final twos = [await two.add(silence)];
        ones.add(await one.finish());
        twos.add(await two.finish());
        _expectSame(await _decode(codec, _joined(ones)), sound);
        final quiet = await _decode(codec, _joined(twos));
        expect(quiet, hasLength(silence.length));
        expect(quiet, everyElement(closeTo(0, .001)));
      });

      test('reads on from where it is, up to the end', () async {
        final sound = _sound(_second + 100);
        final file = await _encode(codec, [sound]);
        final whole = await _decode(codec, file);
        final decoder = await codec.openDecoder(file);
        final read = <double>[];
        for (final count in [1, 100, 959, 961, 5000, 0, _second]) {
          final block = await decoder.read(count);
          read.addAll(block);
          expect(decoder.position, read.length);
        }
        expect(read, whole);
        expect(await decoder.read(10), isEmpty);
        await decoder.close();
      });

      test('a seek lands on its sample, forward and back', () async {
        final sound = _sound(_second * 4);
        final file = await _encode(codec, [sound]);
        final whole = await _decode(codec, file);
        final decoder = await codec.openDecoder(file);
        for (final position in [
          _second * 3 + 17,
          0,
          _second + 1,
          _second,
          959,
          _second * 4 - 4800,
        ]) {
          await decoder.seek(position);
          expect(decoder.position, position);
          final block = await decoder.read(4800);
          expect(block, hasLength(4800));
          _expectSame(block, Float32List.sublistView(whole, position));
        }
        await decoder.seek(-5);
        expect(decoder.position, 0);
        await decoder.seek(_second * 9);
        expect(decoder.position, decoder.length);
        expect(await decoder.read(10), isEmpty);
        await decoder.close();
      });

      test('a file cut short is read as far as it goes', () async {
        final sound = _sound(_second * 4);
        final file = await _encode(codec, [sound]);
        final cut = await _decode(
          codec,
          Uint8List.sublistView(file, 0, file.length * 3 ~/ 4),
        );
        expect(cut.length, greaterThan(_second));
        expect(cut.length, lessThan(sound.length));
        _expectSame(cut, sound);
      });

      test('refuses what is not such a file', () async {
        for (final bytes in [
          Uint8List(0),
          Uint8List(5000),
          Uint8List.fromList(List.generate(5000, (i) => i * 7 % 256)),
        ]) {
          await _expectFailure(
            codec.openDecoder(bytes),
            OggOpusFailed.unreadable,
          );
        }
      });

      test('closed, it takes no more', () async {
        final finished = await codec.startEncoder(_settings);
        final file = await finished.finish();
        await finished.close();
        await expectLater(
          Future(() => finished.add(Float32List(1))),
          throwsStateError,
        );
        final given = await codec.startEncoder(_settings);
        await given.close();
        await given.close();
        await expectLater(Future(given.finish), throwsStateError);
        final decoder = await codec.openDecoder(file);
        await decoder.close();
        await decoder.close();
        await expectLater(Future(() => decoder.read(1)), throwsStateError);
      });

      test('where it cannot work, it says so', () async {
        expect(codec.isAvailable, isTrue);
        final unavailable = harness.unavailable;
        expect(unavailable.isAvailable, isFalse);
        final file = Uint8List(0);
        for (final call in <Future<Object?> Function()>[
          () => unavailable.startEncoder(_settings),
          () => unavailable.openDecoder(file),
          () => unavailable.waveformOf(file),
          () => unavailable.crop(file, start: 0, end: 1),
          () => unavailable.join([file]),
        ]) {
          await _expectFailure(Future(call), OggOpusFailed.unavailable);
        }
      });
    });
  }

  /// Runs what works on whole files (waveform, crop, join) as a test group.
  static void runEditing(FutureOr<OggOpusCodecHarness> Function() create) {
    group('OggOpusCodec editing contract', () {
      late OggOpusCodecHarness harness;
      late OggOpusCodec codec;

      setUp(() async {
        harness = await create();
        codec = harness.codec;
      });
      tearDown(() async => harness.dispose?.call());

      test("a file's waveform is its sound's", () async {
        final sound = _sound(_second * 5);
        final file = await _encode(codec, [sound]);
        for (final length in [AudioWaveform.standardLength, 40]) {
          final live = (AudioWaveformBuilder(
            length: length,
          )..add(sound)).waveform.peaks;
          final read = (await codec.waveformOf(file, length: length)).peaks;
          expect(read, hasLength(length));
          for (var i = 0; i < length; i++) {
            expect(read[i], closeTo(live[i], 3), reason: 'peak $i');
          }
        }
        await _expectFailure(
          codec.waveformOf(Uint8List(100)),
          OggOpusFailed.unreadable,
        );
      });

      test('a crop is that part of the file, to the sample', () async {
        final file = await _encode(codec, [_sound(_second * 4)]);
        final whole = await _decode(codec, file);
        for (final (start, end) in [
          (0, _second),
          (_second + 1, _second * 3 + 500),
          (_second * 2, _second * 9),
          (-10, whole.length),
        ]) {
          final part = await _decode(
            codec,
            await codec.crop(file, start: start, end: end),
          );
          final from = math.max(start, 0);
          expect(part, hasLength(math.min(end, whole.length) - from));
          _expectSame(part, Float32List.sublistView(whole, from));
        }
      });

      test('a crop of nothing fails', () async {
        final file = await _encode(codec, [_sound(_second)]);
        for (final (start, end) in [
          (500, 500),
          (900, 100),
          (_second, _second * 2),
        ]) {
          await _expectFailure(
            codec.crop(file, start: start, end: end),
            OggOpusFailed.emptyRange,
          );
        }
      });

      test('joined files play one after another', () async {
        final sound = _sound(_second * 2);
        final silence = Float32List(_second);
        const slack = OggOpusCodec.packetLength * 2;
        final joined = await codec.join([
          await _encode(codec, [sound]),
          await _encode(codec, [silence]),
          await _encode(codec, [sound]),
        ]);
        final heard = await _decode(codec, joined);
        expect(
          heard.length,
          inInclusiveRange(_second * 5, _second * 5 + slack * 2),
        );
        _expectSame(heard, sound);
        expect(
          Float32List.sublistView(
            heard,
            _second * 2 + slack * 2,
            _second * 3 - slack,
          ),
          everyElement(closeTo(0, .01)),
        );
        expect(
          _loudest(Float32List.sublistView(heard, _second * 4)),
          greaterThan(.3),
        );
      });

      test('one file joined is itself, and none is a mistake', () async {
        final sound = _sound(_second);
        final joined = await codec.join([
          await _encode(codec, [sound]),
        ]);
        final heard = await _decode(codec, joined);
        expect(heard, hasLength(sound.length));
        _expectSame(heard, sound);
        await expectLater(
          Future(() => codec.join(const [])),
          throwsArgumentError,
        );
      });
    });
  }

  static Future<Uint8List> _encode(
    OggOpusCodec codec,
    List<Float32List> blocks,
  ) async {
    final encoder = await codec.startEncoder(_settings);
    return _joined([
      for (final block in blocks) await encoder.add(block),
      await encoder.finish(),
    ]);
  }

  static Uint8List _joined(List<Uint8List> parts) =>
      parts.fold(BytesBuilder(), (file, part) => file..add(part)).takeBytes();

  static Future<Float32List> _decode(OggOpusCodec codec, Uint8List file) async {
    final decoder = await codec.openDecoder(file);
    final samples = await _readAll(decoder);
    expect(samples, hasLength(decoder.length));
    await decoder.close();
    return samples;
  }

  static Future<Float32List> _readAll(OggOpusDecoder decoder) async {
    final samples = <double>[];
    while (true) {
      final block = await decoder.read(_second);
      if (block.isEmpty) return Float32List.fromList(samples);
      samples.addAll(block);
    }
  }

  static Future<void> _expectFailure(Future<Object?> call, String code) =>
      expectLater(
        call,
        throwsA(
          isA<OggOpusFailed>().having((error) => error.code, 'code', code),
        ),
      );

  /// A sound that rises in pitch and swells: no stretch of it is like another,
  /// so sound out of its place shows.
  static Float32List _sound(int length) => Float32List.fromList([
    for (var i = 0; i < length; i++)
      .5 *
          (.6 + .4 * math.sin(i / 7000)) *
          math.sin(2 * math.pi * (300 + i / 400) * i / _second),
  ]);

  static double _loudest(Float32List samples) =>
      samples.fold(0, (loudest, sample) => math.max(loudest, sample.abs()));

  /// Expects [heard] and [sound] to begin alike, as far as both go: as close as
  /// a lossy codec is, and not one sample early or late.
  static void _expectSame(Float32List heard, Float32List sound) {
    const reach = 40;
    final length = math.min(heard.length, sound.length);
    var error = 0.0;
    var energy = 0.0;
    final likeness = Float64List(reach * 2 + 1);
    for (var i = reach; i < length - reach; i++) {
      final difference = heard[i] - sound[i];
      error += difference * difference;
      energy += sound[i] * sound[i];
      for (var lag = -reach; lag <= reach; lag++) {
        likeness[lag + reach] += heard[i] * sound[i + lag];
      }
    }
    expect(error, lessThan(energy * .05), reason: 'it sounds different');
    final best = likeness.indexOf(likeness.reduce(math.max)) - reach;
    expect(best, 0, reason: 'it is $best samples off');
  }
}
