@TestOn('vm')
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/src/sound/device/sound_device_layer_vm.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/src/pcm/pcm_player.dart';
import 'package:mpx_player/src/pcm/pcm_player_backend.dart';
import 'package:mpx_player/testing.dart';

import '../native/simulated_host.dart';

const int _second = OggOpusCodec.sampleRate;

/// A layer over a device whose sound is long on its way out.
final class _LateLayer extends Fake implements SoundDeviceLayer {
  _LateLayer(this._layer);

  final SoundDeviceLayer _layer;

  @override
  Duration get outputDelay => const Duration(milliseconds: 300);

  @override
  SoundSource attach({required int read, required int user, double gain = 1}) =>
      _layer.attach(read: read, user: user, gain: gain);
}

/// The PCM path's engine through the desktop's sound device layer, over silent
/// devices: what plays on Windows and Linux. A Mac runs the same here.
void main() {
  test('the host has the path and the layer', () {
    expect(PcmPlayer.isAvailable, isTrue);
    expect(PlainSoundFiles.isAvailable, isTrue);
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  const voice = MediaKey.remote('voice');
  final files = {
    voice: Float32List.fromList([
      for (var i = 0; i < _second * 12; i++) math.sin(i / 30) * .5,
    ]).buffer.asUint8List(),
    for (final name in ['song.mp3', 'song.flac'])
      MediaKey.remote(name): File('example/assets/$name').readAsBytesSync(),
  };

  late SoundDeviceLayer layer;
  late PcmPlayerBackend backend;

  PcmPlayerBackend backendOver(SoundDeviceLayer over) {
    final backend = PcmPlayerBackend.over(
      files: FakeNativeSoundFiles(),
      plainFiles: const PlainSoundFiles(),
      layer: over,
      read: (source, _) async {
        final name = source.request.cacheKey.value;
        return files[MediaKey.remote(name)] ?? (throw StateError('no $name'));
      },
      sourcesOf: (key) => [
        PlayerSource(
          RangedRequest(
            url: Uri.parse('http://localhost/'),
            cacheKey: BytesCacheKey((key as MediaKey$Remote).id),
          ),
          mimeType: switch (key.id.split('.').last) {
            'mp3' => 'audio/mpeg',
            'flac' => 'audio/flac',
            _ => 'audio/ogg',
          },
        ),
      ],
      arbiter: FakeSoundArbiter(),
      host: SimulatedHost(),
    );
    addTearDown(backend.dispose);
    return backend;
  }

  setUp(() {
    layer = SoundDeviceLayer.open(
      isSilent: true,
      closesAfter: const Duration(milliseconds: 60),
    )!;
    addTearDown(layer.dispose);
    backend = backendOver(layer);
  });

  Future<void> until(PlayerEngine engine, bool Function() isSo) async {
    final watch = Stopwatch()..start();
    while (!isSo()) {
      if (watch.elapsed > const Duration(seconds: 5)) {
        fail('never happened: ${engine.state.value} at ${engine.position}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  Future<PlayerEngine> ready(MediaKey key, {PlayerBackend? of}) async {
    final engine = (of ?? backend).create(key, use: PlayerEngineUse.sound)
      ..prepare();
    addTearDown(engine.dispose);
    await until(engine, () => engine.state.value.phase == PlayerPhase.ready);
    return engine;
  }

  test('a voice plays in the one output of the app', () async {
    final engine = await ready(voice);
    expect(layer.isOutputOpen, isFalse);
    engine.play();
    await until(engine, () => engine.position > const Duration(seconds: 1));
    expect(layer.isOutputOpen, isTrue);
    expect(engine.state.value.phase, PlayerPhase.ready);
  });

  test('paused and played again at once it goes on', () async {
    final engine = await ready(voice);
    engine.play();
    await until(
      engine,
      () => engine.position > const Duration(milliseconds: 200),
    );
    final at = engine.position;
    engine
      ..pause()
      ..play();
    await until(
      engine,
      () => engine.position > at + const Duration(milliseconds: 300),
    );
    expect(engine.state.value.playing, isTrue);
    expect(engine.state.value.isRefused, isFalse);
  });

  test('it has ended once its last sound was heard, and one sought before '
      'that plays on', () async {
    final engine = await ready(voice, of: backendOver(_LateLayer(layer)));
    engine
      ..seekTo(const Duration(milliseconds: 11900))
      ..play();
    await until(engine, () => engine.position >= const Duration(seconds: 12));
    final watch = Stopwatch()..start();
    engine.seekTo(const Duration(milliseconds: 11900));
    await until(engine, () => engine.position >= const Duration(seconds: 12));
    expect(engine.state.value.phase, PlayerPhase.ready);
    expect(layer.isOutputOpen, isTrue);
    await until(engine, () => engine.state.value.phase == PlayerPhase.ended);
    expect(watch.elapsedMilliseconds, greaterThan(390));
  });

  test('closed while its last sound is on its way it tells nothing', () async {
    final engine = await ready(voice, of: backendOver(_LateLayer(layer)));
    engine
      ..seekTo(const Duration(milliseconds: 11900))
      ..play();
    await until(engine, () => engine.position >= const Duration(seconds: 12));
    engine.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 400));
  });

  test('the output closes once it is paused, and at its end', () async {
    final engine = await ready(voice);
    engine.play();
    await until(engine, () => engine.position > Duration.zero);
    engine.pause();
    await until(engine, () => !layer.isOutputOpen);
    engine
      ..seekTo(const Duration(milliseconds: 11800))
      ..play();
    await until(engine, () => layer.isOutputOpen);
    await until(engine, () => engine.state.value.phase == PlayerPhase.ended);
    await until(engine, () => !layer.isOutputOpen);
    expect(engine.position, engine.state.value.duration);
  });

  for (final name in ['song.mp3', 'song.flac']) {
    test('$name plays, seeks and ends', () async {
      final engine = await ready(MediaKey.remote(name));
      expect(engine.state.value.duration!.inMilliseconds, closeTo(12000, 60));
      engine
        ..play()
        ..seekTo(const Duration(seconds: 9));
      await until(
        engine,
        () => engine.position > const Duration(milliseconds: 9300),
      );
      engine.seekTo(const Duration(milliseconds: 11800));
      await until(engine, () => engine.state.value.phase == PlayerPhase.ended);
    });
  }

  test('without an output it is refused, and plays when there is one '
      'again', () async {
    final hanging =
        SoundDeviceLayer.open(
              isSilent: true,
              limit: const Duration(milliseconds: 100),
            )!
            as SoundDeviceLayer$VM;
    addTearDown(hanging.dispose);
    final other = backendOver(hanging);
    final engine = await ready(voice, of: other);
    hanging.stall(const Duration(milliseconds: 400));
    engine.play();
    await until(engine, () => engine.state.value.isRefused);
    expect(engine.state.value.playing, isFalse);
    expect(engine.state.value.phase, PlayerPhase.ready);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    engine.play();
    await until(engine, () => engine.position > Duration.zero);
    expect(engine.state.value.isRefused, isFalse);
  });

  test('it goes on when its device is taken away', () async {
    final engine = await ready(voice);
    engine.play();
    await until(engine, () => engine.position > Duration.zero);
    await (layer as SoundDeviceLayer$VM).lose(SoundDeviceKind.output);
    final at = engine.position;
    await until(
      engine,
      () => engine.position > at + const Duration(milliseconds: 300),
    );
    expect(engine.state.value.playing, isTrue);
  });

  test('a layer that is disposed under it leaves it refused', () async {
    final engine = await ready(voice);
    engine.play();
    await until(engine, () => engine.position > Duration.zero);
    await layer.dispose();
    await until(engine, () => engine.state.value.isRefused);
  });

  test('a file no decoder is there for is refused before it is '
      'tried', () async {
    final player = PolicySharedPlayer(
      arbiter: backend.arbiter,
      policy: SharedPlayerPolicy.$Desktop,
      backends: PlayerBackends(
        table: PlayerEngineTable.$Desktop,
        backends: {PlayerEngineKind.pcm: backend},
      ),
    );
    addTearDown(player.dispose);
    PlaybackItem song(String mimeType) => PlaybackItem(
      key: PlaybackItemKey('chat', mimeType),
      kind: SoundKind.music,
      media: const MediaKey.remote('song.mp3'),
      mimeType: mimeType,
    );
    expect(player.canPlay(song('audio/mpeg')), isTrue);
    expect(player.canPlay(song('audio/mp4')), isFalse);
    player.play(song('audio/mp4'));
    expect(player.refusal.value?.problem, PlaybackProblem.unplayable);
    expect(backend.players, isEmpty);
  });

  for (final key in [voice, const MediaKey.remote('song.mp3')]) {
    group('$key', () {
      PlayerEngineContract.core(
        () => PlayerEngineHarness(
          backend: backend,
          playable: key,
          unplayable: const MediaKey.remote('nowhere'),
          use: PlayerEngineUse.sound,
          settle: () => Future<void>.delayed(const Duration(milliseconds: 20)),
        ),
      );
    });
  }
}
