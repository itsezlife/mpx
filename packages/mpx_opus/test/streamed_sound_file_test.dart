@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_opus/mpx_opus.dart';

const int _second = OggOpusCodec.sampleRate;

void main() {
  final codec = LibopusCodec();
  late Uint8List song;
  late Float32List whole;

  ArrivingSoundBytes arriving(Uint8List file) {
    final arriving = ArrivingSoundBytes(file);
    addTearDown(arriving.dispose);
    return arriving;
  }

  setUpAll(() async {
    // Half a minute that never repeats: 200 KB and more, so that a file's
    // opening does not see all of it.
    final encoder = await codec.startEncoder(
      const OggOpusSettings(bitrate: 64000),
    );
    final file = BytesBuilder();
    final random = math.Random(3);
    for (var second = 0; second < 30; second++) {
      final pitch = 200.0 + random.nextInt(900);
      file.add(
        await encoder.add(
          Float32List.fromList([
            for (var i = 0; i < _second; i++)
              math.sin(2 * math.pi * pitch * i / _second) * .3 +
                  random.nextDouble() * .2,
          ]),
        ),
      );
    }
    file.add(await encoder.finish());
    song = file.takeBytes();
    expect(song.length, greaterThan(180 * 1024));
    final all = CalledSoundFile(codec.openNative(song));
    whole = all.readAll();
    all.close();
  });

  test('a file that is all there is read as one held whole', () {
    final bytes = arriving(song)..land(0);
    final file = CalledSoundFile(codec.openStreamed(bytes.bytes)!);
    expect(file.file.length, whole.length);
    expect(file.file.channels, 1);
    expect(file.readAll(), whole);
    expect(bytes.isClosed, isFalse);
    file.close();
    expect(bytes.isClosed, isTrue);
  });

  test('it opens once its beginning and its end are there', () {
    final bytes = arriving(song);
    NativeSoundFile? file;
    var landed = 0;
    var tries = 0;
    while (file == null) {
      file = codec.openStreamed(bytes.bytes);
      if (file != null) break;
      expect(++tries, lessThan(100));
      final at = bytes.missed.last;
      bytes.land(at, at + 4096);
      landed += 4096;
    }
    expect(landed, lessThan(80 * 1024));
    expect(bytes.missed.first, 0);
    expect(bytes.isClosed, isFalse);
    expect(file.length, whole.length);
    CalledSoundFile(file).close();
  });

  /// [bytes] opened once what that reads came, a page at a time.
  CalledSoundFile opened(ArrivingSoundBytes bytes) {
    while (true) {
      final file = codec.openStreamed(bytes.bytes);
      if (file != null) return CalledSoundFile(file);
      final at = bytes.missed.last;
      bytes.land(at, at + 4096);
    }
  }

  test('read up to what is not there it waits, and goes on from there without '
      'a sample lost', () {
    final bytes = arriving(song);
    final file = opened(bytes);
    final heard = <double>[];
    var waits = 0;
    while (true) {
      final next = file.read(960);
      if (next == null) {
        waits++;
        // Asked again before anything came it still waits.
        expect(file.read(960), isNull);
        final at = bytes.missed.last;
        // Not where a page ends.
        bytes.land(at, at + 7001);
        continue;
      }
      if (next.isEmpty) break;
      heard.addAll(next);
    }
    expect(waits, greaterThan(10));
    expect(Float32List.fromList(heard), whole);
    file.close();
  });

  test('a seek into what is not there waits, asks for little of what lies '
      'between, and gives the samples from there', () {
    for (final to in [
      _second * 20 + 123,
      _second * 9 + 7,
      0,
      _second * 29,
      whole.length - 10,
      whole.length,
    ]) {
      final bytes = arriving(song);
      final file = opened(bytes);
      expect(file.read(960), hasLength(960));
      bytes.missed.clear();
      var answer = file.seek(to);
      for (var tries = 0; answer == NativeSoundBytes.waits; tries++) {
        expect(tries, lessThan(60), reason: '$to');
        final at = bytes.missed.last;
        bytes.land(at, at + 4096);
        answer = file.seek(to);
      }
      expect(answer, 0);
      // A guess of where it is, and from there on.
      expect(bytes.missed.length, lessThan(40), reason: '$to');
      final next = <double>[];
      while (next.length < math.min(4800, whole.length - to)) {
        final part = file.read(960);
        if (part == null) {
          bytes.land(bytes.missed.last, bytes.missed.last + 4096);
        } else {
          next.addAll(part);
        }
      }
      expect(
        next.length,
        greaterThanOrEqualTo(math.min(4800, whole.length - to)),
      );
      // As one that holds the whole file gives them after the same seek.
      final held = CalledSoundFile(codec.openNative(song))..read(960);
      expect(held.seek(to), 0);
      final expected = <double>[];
      while (expected.length < next.length) {
        expected.addAll(held.read(960)!);
      }
      expect(next, expected.take(next.length), reason: '$to');
      held.close();
      file.close();
    }
  });

  test('a seek given up for another one leaves no trace', () {
    final bytes = arriving(song);
    final file = opened(bytes);
    bytes.land(0, 60 * 1024);
    expect(file.seek(_second * 20), NativeSoundBytes.waits);
    // Some of what it asked for came, not all.
    bytes.land(bytes.missed.last, bytes.missed.last + 4096);
    file.seek(_second * 20);
    expect(file.seek(_second), 0);
    final held = CalledSoundFile(codec.openNative(song))..seek(_second);
    expect(file.read(9600), held.read(9600));
    held.close();
    file.close();
  });

  test('bytes that cannot be read are a failure, not a wait', () {
    final bytes = arriving(song)..answer = -7;
    expect(
      () => codec.openStreamed(bytes.bytes),
      throwsA(
        isA<OggOpusFailed>().having(
          (failed) => failed.code,
          'code',
          OggOpusFailed.unreadable,
        ),
      ),
    );
    expect(bytes.isClosed, isFalse);
    bytes.answer = NativeSoundBytes.waits;
    final file = opened(bytes);
    bytes.answer = -7;
    expect(() {
      while (true) {
        file.read(960);
      }
    }, throwsStateError);
    file.close();
  });

  test('bytes that are no sound fail once they are there', () {
    final bytes = arriving(Uint8List(200 * 1024))..land(0);
    expect(
      () => codec.openStreamed(bytes.bytes),
      throwsA(isA<OggOpusFailed>()),
    );
    expect(bytes.isClosed, isFalse);
  });
}
