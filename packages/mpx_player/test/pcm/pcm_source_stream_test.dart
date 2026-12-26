import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:http_bytes_cache/native_reader.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/src/pcm/pcm_player.dart';
import 'package:mpx_player/src/pcm/pcm_source_stream.dart';
import 'package:mpx_player/testing.dart';

import 'arriving_server.dart';

const int _second = OggOpusCodec.sampleRate;

void main() {
  if (!NativeRangedReaders.isAvailable) {
    test('a stream of the PCM path', () {}, skip: 'no native reader here');
    return;
  }
  TestWidgetsFlutterBinding.ensureInitialized();

  // Four seconds, 768 KB.
  final sound = Float32List.fromList([
    for (var i = 0; i < _second * 4; i++) math.sin(i / 30) * .5,
  ]);
  final file = sound.buffer.asUint8List();

  late ArrivingServer server;
  final cancel = CancelToken();

  setUp(() async => server = await ArrivingServer.start(file));

  Future<PcmSourceStream> open() async {
    final stream = await PcmSourceStream.open(
      server.readers,
      server.source,
      cancel,
    );
    addTearDown(stream.close);
    return stream;
  }

  test('a file is opened once what that reads is there, and not all of '
      'it', () async {
    server.let(0, 4096);
    final stream = await open();
    var isOpen = false;
    final opening = stream.openFile(FakeNativeSoundFiles()).then((file) {
      isOpen = true;
      return file;
    });
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(isOpen, isFalse);
    server.let(file.length - 4096);
    final opened = await opening.timeout(const Duration(seconds: 5));
    final player = PcmPlayer.pulled(opened);
    addTearDown(player.dispose);
    expect(player.length, sound.length);
    expect(stream.there, hasLength(2));
  });

  /// [stream]'s player, with what it was told.
  Future<(PcmPlayer, List<Object>)> played(PcmSourceStream stream) async {
    final player = PcmPlayer.pulled(
      await stream.openFile(FakeNativeSoundFiles()),
    );
    final told = <Object>[];
    player.events.listen(told.add);
    stream.feed(player, onChanged: () {}, onFailed: told.add);
    addTearDown(player.dispose);
    return (player, told);
  }

  /// The next [frames] of [player] as a device takes them, the left channel.
  Future<List<double>> pull(PcmPlayer player, int frames) async {
    final left = <double>[];
    while (left.length < frames) {
      if (left.length % 4800 == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
      final block = player.pull(480);
      left.addAll([for (var i = 0; i < 480; i++) block[i * 2]]);
    }
    return left;
  }

  Future<void> until(bool Function() isSo) async {
    final watch = Stopwatch()..start();
    while (!isSo()) {
      if (watch.elapsed > const Duration(seconds: 5)) fail('never happened');
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  /// How many bytes [seconds] of the sound take.
  int bytesOf(double seconds) => (seconds * _second).round() * 4;

  test('its player waits at a hole and goes on as the bytes come', () async {
    server
      ..let(0, bytesOf(.5))
      ..let(file.length - 4096);
    final stream = await open();
    final (player, told) = await played(stream);
    player.play();
    final heard = await pull(player, _second);
    expect(heard[12000], sound[12000]);
    expect(heard.sublist(_second * 3 ~/ 4), everyElement(0));
    expect(told.last, PcmPlayerEvent.waits);
    final at = player.position;
    server.let(0);
    await until(() => told.last == PcmPlayerEvent.goesOn);
    expect((await pull(player, 4800))[1000], sound[at + 1000]);
  });

  test('it goes on only with enough to last a while', () async {
    server
      ..let(0, bytesOf(.5))
      ..let(file.length - 4096);
    final stream = await open();
    final (player, told) = await played(stream);
    player.play();
    await pull(player, _second);
    expect(told.last, PcmPlayerEvent.waits);
    server.let(0, bytesOf(1));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(told.last, PcmPlayerEvent.waits);
    server.let(0, bytesOf(2));
    await until(() => told.last == PcmPlayerEvent.goesOn);
    // The rest of the file is enough, however short.
    await pull(player, _second * 2);
    expect(told.last, PcmPlayerEvent.waits);
    server.let(0);
    await until(() => told.last == PcmPlayerEvent.goesOn);
  });

  test('a seek fetches what lies there, not what lies between', () async {
    server
      ..let(0, bytesOf(.5))
      ..let(file.length - 4096);
    final stream = await open();
    final (player, told) = await played(stream);
    player.play();
    await pull(player, 4800);
    server.asked.clear();
    server.let(bytesOf(3), bytesOf(4));
    player.seek(_second * 3);
    await until(() => told.contains(PcmPlayerEvent.goesOn));
    expect((await pull(player, 4800))[1000], sound[_second * 3 + 1000]);
    expect(server.asked, [bytesOf(3)]);
    expect(stream.there, hasLength(2));
  });

  test('bytes the player waits for and that do not come are told, once it '
      'misses them', () async {
    server
      ..let(0, bytesOf(1))
      ..let(file.length - 4096);
    final stream = await open();
    final (player, told) = await played(stream);
    server.breakOff();
    player.play();
    await pull(player, _second ~/ 2);
    // What is there is played all the same.
    expect(told, isEmpty);
    await pull(player, _second);
    await until(() => told.length > 1);
    expect(told, unorderedEquals([PcmPlayerEvent.waits, isA<StateError>()]));
  });

  test('an opening whose bytes do not come fails', () async {
    server.let(0, 4096);
    final stream = await open();
    final opening = stream.openFile(FakeNativeSoundFiles());
    final failed = expectLater(opening, throwsStateError);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    server.breakOff();
    await failed.timeout(const Duration(seconds: 5));
  });

  test('cancelled or closed while it opens it ends', () async {
    server.let(0, 4096);
    final own = CancelToken();
    final cancelled = await PcmSourceStream.open(
      server.readers,
      server.source,
      own,
    );
    addTearDown(cancelled.close);
    final closed = await open();
    final ends = [
      expectLater(
        cancelled.openFile(FakeNativeSoundFiles()),
        throwsA(anything),
      ),
      expectLater(closed.openFile(FakeNativeSoundFiles()), throwsA(anything)),
    ];
    await Future<void>.delayed(const Duration(milliseconds: 50));
    own.cancel();
    await closed.close();
    await ends.wait.timeout(const Duration(seconds: 2));
  });

  test('a file that became another one is not played on', () async {
    server
      ..let(0, bytesOf(.5))
      ..let(file.length - 4096);
    final stream = await open();
    final (player, told) = await played(stream);
    player.play();
    server
      ..tag = '"other"'
      ..let(0);
    await pull(player, _second * 4);
    await until(() => told.whereType<StateError>().isNotEmpty);
  });

  test('one that became another between its opening and its player is told '
      'to the player', () async {
    server
      ..let(0, bytesOf(.5))
      ..let(file.length - 4096);
    final stream = await open();
    final opened = await stream.openFile(FakeNativeSoundFiles());
    final player = PcmPlayer.pulled(opened);
    addTearDown(player.dispose);
    final other = await server.ranged.open(server.source);
    final reset = other.events.firstWhere((event) => event is RangesReset);
    server
      ..tag = '"other"'
      ..let(0);
    unawaited(
      other
          .ensure(ByteRange(bytesOf(2), bytesOf(2) + 1))
          .catchError((Object _) {}),
    );
    await reset.timeout(const Duration(seconds: 5));
    await pumpEventQueue();
    final told = <Object>[];
    stream.feed(player, onChanged: () {}, onFailed: told.add);
    await pumpEventQueue();
    expect(told, [isA<StateError>()]);
  });

  test('more of the file is told as it comes', () async {
    server
      ..let(0, 4096)
      ..let(file.length - 4096);
    const key = MediaKey.remote('voice');
    final scope = AssetCacheScope(
      producer: FakeAssetProducer(),
      clock: PlaybackClock(ticks: ManualPlaybackTickSource()),
      autoDownload: AutoDownloadPolicy.always,
    );
    addTearDown(scope.dispose);
    final shown = scope.attach(
      key,
      const AssetSpec(pixelWidth: 64, pixelHeight: 64),
      const AssetProfile(),
    );
    addTearDown(shown.detach);
    final told = <AssetTransfer>[];
    shown.addListener(() => told.add(shown.transfer));
    AssetOutsideReader? reader;
    final stream = await PcmSourceStream.open(
      server.readers,
      server.source,
      cancel,
      watchSource: (_) => reader = scope.openOutsideReader(key),
    );
    addTearDown(stream.close);
    final player = PcmPlayer.pulled(
      await stream.openFile(FakeNativeSoundFiles()),
    );
    addTearDown(player.dispose);
    var changes = 0;
    stream.feed(player, onChanged: () => changes++, onFailed: (_) {});
    server.let(0);
    player.play();
    await pull(player, _second * 3);
    await until(() => stream.there.length == 1);
    expect(stream.there, [(0.0, 1.0)]);
    expect(changes, greaterThan(1));
    expect(
      told.whereType<AssetTransfer$Receiving>().map((it) => it.total),
      contains(file.length),
    );
    await stream.close();
    expect(reader?.isClosed, isTrue);
  });
}
