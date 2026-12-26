/// The WASM build in its worker, in a real browser. Not a part of
/// `unit_test.dart`, which runs on the VM:
///
/// ```shell
/// flutter test --platform chrome test/browser/libopus_codec_browser_test.dart
/// ```
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_opus/mpx_opus.dart';
import 'package:web/web.dart' as web;

// The test server has no assets of a built app; it serves a package's lib.
final Uri _worker = Uri(path: '/packages/mpx_opus/assets/mpx_opus_worker.js');
final Uri _module = Uri(path: '/packages/mpx_opus/assets/mpx_opus.wasm');

Future<Uint8List> _written(String name) async {
  final answer = await web.window.fetch('/files/written/$name'.toJS).toDart;
  expect(answer.status, 200);
  return (await answer.arrayBuffer().toDart).toDart.asUint8List();
}

void main() {
  final codec = LibopusCodec(
    web: LibopusWebFiles(worker: _worker, module: _module),
  );

  OggOpusCodecHarness create() => OggOpusCodecHarness(
    codec: codec,
    unavailable: LibopusCodec.unavailable(),
  );
  OggOpusCodecContract.run(create);
  OggOpusCodecContract.runEditing(create);

  test('files the native library wrote are read, and cut the same', () async {
    final file = await _written('take.ogg');
    final decoder = await codec.openDecoder(file);
    expect(decoder.length, OggOpusCodec.sampleRate * 5 + 4321);
    await decoder.close();
    final cut = await codec.crop(
      file,
      start: OggOpusCodec.sampleRate + 4000,
      end: OggOpusCodec.sampleRate * 4 + 77,
    );
    final native = await _written('cropped.ogg');
    // All but the pages' numbers, which are drawn anew.
    expect(cut, hasLength(native.length));
    final [one, other] = [
      for (final bytes in [cut, native])
        await (await codec.openDecoder(bytes)).read(OggOpusCodec.sampleRate),
    ];
    expect(one, other);
  });

  test('a view is taken for what it shows, and left as it was', () async {
    final file = await _written('take.ogg');
    final roomy = Uint8List(file.length + 1000)..setAll(500, file);
    final view = Uint8List.sublistView(roomy, 500, 500 + file.length);
    final decoder = await codec.openDecoder(view);
    expect(decoder.length, OggOpusCodec.sampleRate * 5 + 4321);
    await decoder.close();
    expect(view, file);
  });

  for (final (name, web) in [
    (
      'library',
      LibopusWebFiles(
        worker: _worker,
        module: Uri(path: '/nowhere.wasm'),
      ),
    ),
    (
      'worker',
      LibopusWebFiles(
        worker: Uri(path: '/nowhere.js'),
        module: _module,
      ),
    ),
  ]) {
    test('a $name that is not there fails each call, and the next asks '
        'again', () async {
      final broken = LibopusCodec(web: web);
      expect(broken.isAvailable, isTrue);
      for (var i = 0; i < 2; i++) {
        await expectLater(
          broken.startEncoder(const OggOpusSettings(bitrate: 32000)),
          throwsA(
            isA<OggOpusFailed>()
                .having((error) => error.code, 'code', OggOpusFailed.codec)
                .having((error) => error.cause, 'cause', isNotNull),
          ),
        );
      }
    });
  }

  test('what it takes', () async {
    const seconds = 60;
    final sound = Float32List.fromList([
      for (var i = 0; i < OggOpusCodec.sampleRate * seconds; i++)
        .4 * math.sin(i / 25) * math.sin(i / 3000),
    ]);
    final watch = Stopwatch()..start();
    final encoder = await codec.startEncoder(
      const OggOpusSettings(bitrate: 32000),
    );
    final file = Uint8List.fromList([
      ...await encoder.add(sound),
      ...await encoder.finish(),
    ]);
    final written = watch.elapsedMilliseconds;
    watch.reset();
    final decoder = await codec.openDecoder(file);
    expect(await decoder.read(decoder.length), hasLength(sound.length));
    await decoder.close();
    final read = watch.elapsedMilliseconds;
    watch.reset();
    await codec.waveformOf(file);
    // For the record, in the log of the run.
    // ignore: avoid_print
    print(
      'a minute: written in $written ms, read in $read ms, '
      'its waveform in ${watch.elapsedMilliseconds} ms',
    );
  });
}
