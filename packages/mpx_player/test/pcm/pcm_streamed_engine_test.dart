import 'dart:io' show sleep;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:http_bytes_cache/native_reader.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/src/pcm/pcm_player.dart';
import 'package:mpx_player/src/pcm/pcm_player_backend.dart';
import 'package:mpx_player/src/pcm/pcm_source_stream.dart';
import 'package:mpx_player/testing.dart';

import '../native/simulated_host.dart';
import 'arriving_server.dart';
import 'bare_files.dart';

const int _second = OggOpusCodec.sampleRate;

/// The PCM path's engine over a file that is still on its way through the bytes
/// cache.
void main() {
  if (!NativeRangedReaders.isAvailable) {
    test('a streamed engine', () {}, skip: 'no native reader here');
    return;
  }
  TestWidgetsFlutterBinding.ensureInitialized();

  const song = MediaKey.remote('song');
  // Twelve seconds, 2.3 MB.
  final file = Float32List.fromList([
    for (var i = 0; i < _second * 12; i++) math.sin(i / 30) * .5,
  ]).buffer.asUint8List();

  late ArrivingServer server;
  late PcmPlayerBackend backend;
  late SoundDeviceLayer? layer;

  setUp(() async {
    server = await ArrivingServer.start(file);
    // Where a player has no output of its own.
    layer = PcmPlayer.hasOutput ? null : SoundDeviceLayer.open(isSilent: true);
    if (layer case final layer?) addTearDown(layer.dispose);
    backend = PcmPlayerBackend.over(
      files: const BareFiles(),
      read: (_, _) => throw StateError('read whole'),
      stream: (source, cancel) =>
          PcmSourceStream.open(server.readers, source, cancel),
      sourcesOf: (key) => [
        PlayerSource(
          key == song
              ? server.source
              : RangedRequest(
                  url: Uri.parse('http://127.0.0.1:1/nowhere'),
                  cacheKey: const BytesCacheKey('nowhere'),
                ),
          mimeType: 'audio/ogg',
        ),
      ],
      arbiter: FakeSoundArbiter(),
      layer: layer,
      host: SimulatedHost(),
      output: const PcmOutput.silent(),
    );
    addTearDown(backend.dispose);
  });

  /// How many bytes [seconds] of the song take.
  int bytesOf(double seconds) => (seconds * _second).round() * 4;

  Future<void> until(
    PlayerEngine engine,
    bool Function(PlayerState state) isSo,
  ) async {
    final watch = Stopwatch()..start();
    while (!isSo(engine.state.value)) {
      if (watch.elapsed > const Duration(seconds: 5)) {
        fail('never happened: ${engine.state.value} at ${engine.position}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  Future<PlayerEngine> ready() async {
    final engine = backend.create(song, use: PlayerEngineUse.sound)..prepare();
    addTearDown(engine.dispose);
    await until(engine, (state) => state.phase == PlayerPhase.ready);
    return engine;
  }

  test('is ready with a part of its file, and says which', () async {
    server
      ..let(0, bytesOf(2))
      ..let(file.length - 4096);
    final engine = await ready();
    expect(engine.state.value.duration, const Duration(seconds: 12));
    await until(engine, (state) => state.buffered.length == 2);
    expect(
      engine.state.value.isBuffered(const Duration(milliseconds: 500)),
      isTrue,
    );
    expect(engine.state.value.isBuffered(const Duration(seconds: 6)), isFalse);
    expect(engine.state.value.buffered.last.end, const Duration(seconds: 12));
  });

  test('at a hole it buffers, still to play, and goes on where it '
      'stood', () async {
    server
      ..let(0, bytesOf(1))
      ..let(file.length - 4096);
    final engine = await ready();
    engine.play();
    await until(engine, (state) => state.phase == PlayerPhase.buffering);
    expect(engine.state.value.playing, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final at = engine.position;
    expect(at.inMilliseconds, closeTo(1000, 30));
    server.let(0);
    await until(engine, (state) => state.phase == PlayerPhase.ready);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(
      engine.position - at,
      allOf(
        greaterThan(const Duration(milliseconds: 100)),
        lessThan(const Duration(milliseconds: 400)),
      ),
    );
  });

  test('a seek to what is not there buffers at its place, and comes back to '
      'what is', () async {
    server
      ..let(0, bytesOf(2))
      ..let(file.length - 4096);
    final engine = await ready();
    engine
      ..play()
      ..seekTo(const Duration(seconds: 6));
    await until(engine, (state) => state.phase == PlayerPhase.buffering);
    expect(engine.position, const Duration(seconds: 6));
    engine.seekTo(const Duration(milliseconds: 500));
    await until(engine, (state) => state.phase == PlayerPhase.ready);
    expect(engine.position, lessThan(const Duration(seconds: 1)));

    engine.seekTo(const Duration(seconds: 6));
    await until(engine, (state) => state.phase == PlayerPhase.buffering);
    server.let(bytesOf(6), bytesOf(8));
    await until(engine, (state) => state.phase == PlayerPhase.ready);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(engine.position, greaterThan(const Duration(seconds: 6)));
  });

  test('started where nothing is yet it buffers, not ready', () async {
    server
      ..let(0, bytesOf(1))
      ..let(file.length - 4096);
    final engine = backend.create(song, use: PlayerEngineUse.sound)
      ..prepare(startAt: const Duration(seconds: 6));
    addTearDown(engine.dispose);
    await until(engine, (state) => state.phase == PlayerPhase.buffering);
    expect(engine.position, const Duration(seconds: 6));
  });

  test('bytes that never come leave it buffering, paused or let go of at '
      'will', () async {
    server
      ..let(0, bytesOf(1))
      ..let(file.length - 4096);
    final engine = await ready();
    engine
      ..seekTo(const Duration(seconds: 6))
      ..play();
    await until(engine, (state) => state.phase == PlayerPhase.buffering);
    engine.pause();
    expect(engine.state.value.playing, isFalse);
    expect(engine.state.value.phase, PlayerPhase.buffering);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(engine.state.value.phase, PlayerPhase.buffering);
    engine.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });

  test('bytes that do not come fail it once it needs them, and a new one plays '
      'on', () async {
    server
      ..let(0, bytesOf(1))
      ..let(file.length - 4096);
    final engine = await ready();
    server.breakOff();
    engine.play();
    await until(engine, (state) => state.phase == PlayerPhase.failed);
    expect(engine.state.value.error, isNotNull);
    expect(engine.position.inMilliseconds, closeTo(900, 150));

    server
      ..mend()
      ..let(0);
    final next = backend.create(song, use: PlayerEngineUse.sound)
      ..prepare(startAt: engine.position)
      ..play();
    addTearDown(next.dispose);
    await until(next, (state) => state.phase == PlayerPhase.ready);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(next.position, greaterThan(engine.position));
  });

  test('let go of while it opens it ends quietly', () async {
    server.let(0, 4096);
    final engine = backend.create(song, use: PlayerEngineUse.sound)..prepare();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    engine.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(engine.state.value.phase, PlayerPhase.preparing);
    server.let(0);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(backend.players, isEmpty);
  });

  test('a file on the device is read whole', () async {
    var isRead = false;
    final local = PcmPlayerBackend.over(
      files: const BareFiles(),
      read: (source, _) async {
        isRead = true;
        return file;
      },
      stream: (_, _) => throw StateError('streamed'),
      sourcesOf: (_) => [
        PlayerSource.local(Uri.file('/song.ogg'), mimeType: 'audio/ogg'),
      ],
      arbiter: FakeSoundArbiter(),
      layer: layer,
      host: SimulatedHost(),
      output: const PcmOutput.silent(),
    );
    addTearDown(local.dispose);
    final engine = local.create(song, use: PlayerEngineUse.sound)..prepare();
    addTearDown(engine.dispose);
    await until(engine, (state) => state.phase == PlayerPhase.ready);
    expect(isRead, isTrue);
  });

  group('all of it there', () {
    setUp(() => server.let(0));
    PlayerEngineContract.core(
      () => PlayerEngineHarness(
        backend: backend,
        playable: song,
        unplayable: const MediaKey.remote('nowhere'),
        use: PlayerEngineUse.sound,
        settle: () => Future<void>.delayed(const Duration(milliseconds: 20)),
      ),
    );
  });

  test('an output that did not run, told once it plays again, is no '
      'hole', () async {
    server.let(0);
    final engine = await ready();
    engine.play();
    await until(engine, (_) => engine.position > Duration.zero);
    engine.pause();
    await Future<void>.delayed(const Duration(milliseconds: 700));
    backend.players.single.stallOutput(const Duration(milliseconds: 3400));
    engine.play();
    // The player gives up while nothing here runs, so that is told late.
    sleep(const Duration(milliseconds: 3200));
    engine.play();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(engine.state.value.phase, PlayerPhase.ready);
    expect(engine.state.value.playing, isTrue);
  }, skip: !PcmPlayer.hasOutput);
}
