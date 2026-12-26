@TestOn('vm')
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/mpx_opus.dart';

void main() {
  final codec = LibopusCodec();
  final take = File('test/files/written/take.ogg').readAsBytesSync();

  test('a player reads a file through addresses as the decoder does', () async {
    final file = codec.openNative(take);
    final decoder = await codec.openDecoder(take);
    expect(file.channels, decoder.channels);
    expect(file.length, decoder.length);

    final user = Pointer<Void>.fromAddress(file.user);
    final read =
        Pointer<
              NativeFunction<
                Int64 Function(Pointer<Void>, Pointer<Float>, Int64)
              >
            >.fromAddress(file.read)
            .asFunction<int Function(Pointer<Void>, Pointer<Float>, int)>();
    final seek =
        Pointer<
              NativeFunction<Int32 Function(Pointer<Void>, Int64)>
            >.fromAddress(file.seek)
            .asFunction<int Function(Pointer<Void>, int)>();
    final close =
        Pointer<NativeFunction<Void Function(Pointer<Void>)>>.fromAddress(
          file.close,
        ).asFunction<void Function(Pointer<Void>)>();
    using((arena) {
      final out = arena<Float>(4800 * file.channels);
      Float32List next() {
        final count = read(user, out, 4800);
        return Float32List.fromList(out.asTypedList(count * file.channels));
      }

      final first = next();
      expect(first, hasLength(4800 * file.channels));
      expect(seek(user, 0), 0);
      expect(next(), first);
      expect(seek(user, file.length), 0);
      expect(next(), isEmpty);
    });
    close(user);
    await decoder.close();
  });

  test('bytes that are no sound fail as they do for a decoder', () {
    expect(
      () => codec.openNative(Uint8List(100)),
      throwsA(
        isA<OggOpusFailed>().having(
          (failed) => failed.code,
          'code',
          OggOpusFailed.unreadable,
        ),
      ),
    );
    expect(
      () => LibopusCodec.unavailable().openNative(take),
      throwsA(
        isA<OggOpusFailed>().having(
          (failed) => failed.code,
          'code',
          OggOpusFailed.unavailable,
        ),
      ),
    );
  });
}
