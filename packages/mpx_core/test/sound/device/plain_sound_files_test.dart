@TestOn('vm')
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

/// Reads an opened file through its addresses, as a player does.
final class _Called {
  _Called(this.file) {
    addTearDown(
      () => Pointer<NativeFunction<Void Function(Pointer<Void>)>>.fromAddress(
        file.close,
      ).asFunction<void Function(Pointer<Void>)>()(_user),
    );
  }

  final NativeSoundFile file;

  Pointer<Void> get _user => Pointer.fromAddress(file.user);

  Float32List read(int count) => using((arena) {
    final out = arena<Float>(count * file.channels);
    final got =
        Pointer<
              NativeFunction<
                Int64 Function(Pointer<Void>, Pointer<Float>, Int64)
              >
            >.fromAddress(file.read)
            .asFunction<int Function(Pointer<Void>, Pointer<Float>, int)>()(
          _user,
          out,
          count,
        );
    if (got < 0) throw StateError('cannot be read');
    return Float32List.fromList(out.asTypedList(got * file.channels));
  });

  Float32List readAll() => Float32List.fromList([
    for (var next = read(960); next.isNotEmpty; next = read(960)) ...next,
  ]);

  int seek(int position) =>
      Pointer<NativeFunction<Int32 Function(Pointer<Void>, Int64)>>.fromAddress(
        file.seek,
      ).asFunction<int Function(Pointer<Void>, int)>()(_user, position);
}

/// A WAV of [values], 16 bits each.
Uint8List _wav(List<double> values, {int channels = 1, int rate = 48000}) {
  final file = ByteData(44 + values.length * 2);
  void text(int at, String text) {
    for (final (i, unit) in text.codeUnits.indexed) {
      file.setUint8(at + i, unit);
    }
  }

  text(0, 'RIFF');
  text(8, 'WAVEfmt ');
  text(36, 'data');
  file
    ..setUint32(4, 36 + values.length * 2, Endian.little)
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, channels, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * channels * 2, Endian.little)
    ..setUint16(32, channels * 2, Endian.little)
    ..setUint16(34, 16, Endian.little)
    ..setUint32(40, values.length * 2, Endian.little);
  for (final (i, value) in values.indexed) {
    file.setInt16(44 + i * 2, (value * 32767).round(), Endian.little);
  }
  return file.buffer.asUint8List();
}

/// WAV, MP3 and FLAC files read by native code. The library is built on the
/// hosts the tests run on: see hook/build.dart.
void main() {
  const files = PlainSoundFiles();
  final sound = [for (var i = 0; i < 9600; i++) math.sin(i * i / 40000) * .5];

  test('a WAV is read as it is, from any place, to its end', () {
    final file = _Called(files.openNative(_wav(sound)));
    expect(file.file.channels, 1);
    expect(file.file.length, sound.length);
    final all = file.readAll();
    expect(all, hasLength(sound.length));
    for (var i = 0; i < sound.length; i++) {
      expect(all[i], closeTo(sound[i], .001));
    }
    expect(file.seek(4321), 0);
    expect(file.read(100), all.sublist(4321, 4421));
    expect(file.seek(sound.length), 0);
    expect(file.read(100), isEmpty);
    expect(file.seek(0), 0);
    expect(file.read(100), all.sublist(0, 100));
  });

  Uint8List kept(String name) =>
      File('test/sound/device/files/$name').readAsBytesSync();

  test('an MP3 and a FLAC are read whole, their lengths known '
      'before', () {
    // A tone a tenth of a second long; the MP3's encoder pads its ends.
    for (final (name, channels, length) in [
      ('tone.mp3', 2, inInclusiveRange(4700, 7500)),
      ('tone.flac', 1, closeTo(4800, 50)),
    ]) {
      final file = _Called(files.openNative(kept(name)));
      expect(file.file.channels, channels);
      expect(file.file.length, length);
      final all = file.readAll();
      expect(all.length / channels, closeTo(file.file.length, 32));
      expect(all.reduce(math.max), greaterThan(.07));
      expect(file.seek(0), 0);
      // The filter between two rates starts anew at each place.
      final again = file.read(960);
      for (var i = 10 * channels; i < again.length; i++) {
        expect(again[i], closeTo(all[i], .001));
      }
    }
  });

  test('a sound of another rate and of more channels comes out at 48 kHz with '
      'two', () {
    final file = _Called(
      files.openNative(
        _wav(List.filled(6 * 4410, .25), channels: 6, rate: 44100),
      ),
    );
    expect(file.file.channels, 2);
    expect(file.file.length, closeTo(4800, 2));
    expect(file.readAll().length / 2, closeTo(4800, 32));
  });

  test('bytes that are no sound, and files cut short, are refused or read, '
      'not more', () {
    expect(() => files.openNative(Uint8List(0)), throwsFormatException);
    expect(() => files.openNative(Uint8List(100)), throwsFormatException);
    for (final whole in [kept('tone.mp3'), kept('tone.flac'), _wav(sound)]) {
      for (var end = 0; end < whole.length; end += 97) {
        try {
          final file = _Called(
            files.openNative(Uint8List.sublistView(whole, 0, end)),
          );
          expect(
            file.readAll().length,
            lessThanOrEqualTo(file.file.length * file.file.channels),
          );
          file.seek(file.file.length ~/ 2);
          file.read(960);
        } on FormatException {
          continue;
        }
      }
    }
  });

  test('a seek in a sound of another rate leaves nothing of the old '
      'place', () {
    // Quiet, then a level no filter blurs.
    final file = _Called(
      files.openNative(
        _wav([
          ...List.filled(22050, 0),
          ...List.filled(22050, .5),
        ], rate: 44100),
      ),
    );
    expect(file.read(960), everyElement(0));
    expect(file.seek(36000), 0);
    expect(file.read(960).skip(100), everyElement(closeTo(.5, .01)));
    expect(file.seek(1000), 0);
    expect(file.read(960).skip(100), everyElement(closeTo(0, .001)));
  });
}
