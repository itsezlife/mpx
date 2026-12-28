import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/src/pcm/pcm_player.dart';
import 'package:mpx_player/src/pcm/pcm_player_backend.dart';
import 'package:mpx_player/testing.dart';

import '../native/simulated_host.dart';

const int _second = OggOpusCodec.sampleRate;

/// Files whose bytes say how many tenths of a second they last; none says that
/// they are no file, and a second byte after how many it breaks off.
final class _Files implements NativeSoundFiles {
  @override
  NativeSoundFile openNative(Uint8List file) => file.isEmpty
      ? throw const OggOpusFailed(OggOpusFailed.unreadable)
      : PcmPlayer.drawn(
          Float32List(file.first * _second ~/ 10)
            ..fillRange(0, file.first * _second ~/ 10, .5),
          breaksAt: file.length > 1 ? file[1] * _second ~/ 10 : null,
        );
}

/// The engine of the PCM path, over the real native player and an output that
/// takes the time of a real one and is heard by nobody.
void main() {
  if (!PcmPlayer.hasOutput) {
    test('the PCM engine', () {}, skip: 'no output of its own here');
    return;
  }
  TestWidgetsFlutterBinding.ensureInitialized();

  const voice = MediaKey.remote('voice');
  const short = MediaKey.remote('short');
  const garbage = MediaKey.remote('garbage');
  const broken = MediaKey.remote('broken');

  late SimulatedHost host;
  late FakeSoundArbiter arbiter;
  late PcmPlayerBackend backend;
  late Map<MediaKey, List<PlayerSource>> sources;

  PlayerSource source(String id, {String mimeType = 'audio/ogg'}) =>
      PlayerSource(
        RangedRequest(
          url: Uri.parse('https://example.com/$id'),
          cacheKey: BytesCacheKey(id),
        ),
        mimeType: mimeType,
      );

  Future<Uint8List> read(PlayerSource source, CancelToken cancel) async =>
      Uint8List.fromList(switch (source.request.cacheKey.value) {
        'voice' => [120],
        'short' => [3],
        'broken' => [20, 5],
        'garbage' => const [],
        final id => throw StateError('no bytes of $id'),
      });

  PcmPlayerBackend open(
    PcmOutput output, {
    PlayerEngineTable table = PlayerEngineTable.$Desktop,
  }) {
    final backend = PcmPlayerBackend.over(
      files: _Files(),
      read: read,
      sourcesOf: (key) => sources[key] ?? const [],
      arbiter: arbiter,
      host: host,
      table: table,
      output: output,
    );
    addTearDown(backend.dispose);
    return backend;
  }

  setUp(() {
    host = SimulatedHost();
    arbiter = FakeSoundArbiter();
    sources = {
      for (final key in [voice, short, garbage, broken])
        key: [source((key as MediaKey$Remote).id)],
    };
    backend = open(const PcmOutput.silent());
  });

  PlayerEngineContract.core(
    () => PlayerEngineHarness(
      backend: backend,
      playable: voice,
      unplayable: garbage,
      use: PlayerEngineUse.sound,
      settle: () => Future<void>.delayed(const Duration(milliseconds: 20)),
    ),
  );

  PlayerEngineContract.tap(
    () => PlayerEngineHarness(
      backend: backend,
      playable: voice,
      unplayable: garbage,
      settle: () => Future<void>.delayed(const Duration(milliseconds: 20)),
    ),
  );

  Future<void> until(
    PlayerEngine engine,
    bool Function(PlayerState state) done,
  ) async {
    for (var i = 0; i < 200; i++) {
      if (done(engine.state.value)) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('never happened: ${engine.state.value} at ${engine.position}');
  }

  Future<PlayerEngine> ready(
    MediaKey key, {
    PlayerEngineUse use = PlayerEngineUse.sound,
  }) async {
    final engine = backend.create(key, use: use)..prepare();
    addTearDown(engine.dispose);
    await until(engine, (state) => state.phase == PlayerPhase.ready);
    return engine;
  }

  test('a pass that does not loop ends at the end, the wish to play '
      'staying', () async {
    final engine = await ready(short);
    engine.play();
    await until(engine, (state) => state.phase == PlayerPhase.ended);

    expect(engine.position, const Duration(milliseconds: 300));
    expect(engine.state.value.playing, isTrue);
  });

  group('over a device whose sound is long on its way', () {
    const latency = Duration(milliseconds: 300);
    setUp(() => backend = open(const PcmOutput.silent(latency: latency)));

    // Its last sound was handed over, and is not heard yet.
    Future<PlayerEngine> atItsLastSound({bool isLooping = false}) async {
      final engine = await ready(short);
      engine
        ..setLooping(looping: isLooping)
        ..play();
      final player = backend.players.single;
      while (player.isPlaying) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await Future<void>.delayed(const Duration(milliseconds: 30));
      return engine;
    }

    test('it has ended once the last sound was heard', () async {
      final engine = await atItsLastSound();
      expect(engine.state.value.phase, PlayerPhase.ready);
      expect(engine.position, lessThan(const Duration(milliseconds: 300)));
      await until(engine, (state) => state.phase == PlayerPhase.ended);
      expect(
        PcmPlayer.now,
        greaterThanOrEqualTo(backend.players.single.stats.silentAt!),
      );
    });

    test('sought before that it plays on from there', () async {
      final engine = await atItsLastSound();
      engine.seekTo(const Duration(milliseconds: 50));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(backend.players.single.isPlaying, isTrue);
      expect(engine.state.value.phase, PlayerPhase.ready);
    });

    test('told to loop before that it starts again', () async {
      final engine = await atItsLastSound();
      engine.setLooping(looping: true);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(backend.players.single.isPlaying, isTrue);
      expect(engine.state.value.phase, PlayerPhase.ready);
    });

    test('a loop does not wait for it', () async {
      final engine = await atItsLastSound(isLooping: true);
      expect(backend.players.single.isPlaying, isTrue);
      expect(engine.state.value.phase, PlayerPhase.ready);
    });
  });

  test('a looping pass starts again', () async {
    final engine = await ready(short);
    engine
      ..setLooping(looping: true)
      ..play();
    final phases = <PlayerPhase>{};
    engine.state.addListener(() => phases.add(engine.state.value.phase));
    var passes = 0;
    var last = Duration.zero;
    final watch = Stopwatch()..start();
    while (passes < 2 && watch.elapsed < const Duration(seconds: 3)) {
      final now = engine.position;
      if (now < last) passes++;
      last = now;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    expect(passes, 2);
    expect(phases, isNot(contains(PlayerPhase.ended)));
  });

  test('playing at the end starts from the beginning', () async {
    final engine = await ready(short);
    engine.play();
    await until(engine, (state) => state.phase == PlayerPhase.ended);
    engine.play();
    expect(engine.state.value.phase, PlayerPhase.ready);
    expect(engine.position, lessThan(const Duration(milliseconds: 100)));
    await until(engine, (state) => state.phase == PlayerPhase.ended);
  });

  test('sought away from its end it plays on from there', () async {
    final engine = await ready(short);
    engine.play();
    await until(engine, (state) => state.phase == PlayerPhase.ended);
    engine.seekTo(const Duration(milliseconds: 100));
    expect(engine.state.value.phase, PlayerPhase.ready);
    expect(engine.position, const Duration(milliseconds: 100));
    await until(engine, (state) => state.phase == PlayerPhase.ended);

    engine
      ..pause()
      ..seekTo(const Duration(milliseconds: 100));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(engine.position, const Duration(milliseconds: 100));
    expect(engine.state.value.phase, PlayerPhase.ready);
  });

  test('a seek the moment it ends is not lost to the end', () async {
    for (var i = 0; i < 10; i++) {
      final engine = await ready(short);
      engine.play();
      // Dart is busy as it ends, so the end is told after the seek.
      final watch = Stopwatch()..start();
      while (watch.elapsedMilliseconds < 400 + i) {}
      engine.seekTo(const Duration(milliseconds: 50));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(engine.state.value.phase, PlayerPhase.ready);
      expect(engine.position, greaterThan(const Duration(milliseconds: 60)));
      engine.dispose();
    }
  });

  test('paused the moment a loop ends it stands at its beginning', () async {
    final engine = await ready(short);
    engine
      ..setLooping(looping: true)
      ..play();
    final watch = Stopwatch()..start();
    while (watch.elapsedMilliseconds < 400) {}
    engine.pause();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(engine.position, Duration.zero);
    expect(engine.state.value.phase, PlayerPhase.ready);
  });

  test('an output that does not open refuses the play, and the next one is a '
      'new try', () async {
    backend = open(const PcmOutput.silent(limit: Duration(milliseconds: 100)));
    final engine = await ready(voice);
    backend.players.single.stallOutput(const Duration(milliseconds: 300));
    engine.play();
    await until(engine, (state) => state.isRefused);
    expect(engine.state.value.playing, isFalse);
    expect(engine.state.value.phase, PlayerPhase.ready);

    await Future<void>.delayed(const Duration(milliseconds: 300));
    engine.play();
    expect(engine.state.value.isRefused, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(engine.position, greaterThan(Duration.zero));
    expect(engine.state.value.playing, isTrue);
  });

  test('a refusal of the play before does not end the next one', () async {
    backend = open(const PcmOutput.silent(limit: Duration(milliseconds: 100)));
    final engine = await ready(voice);
    backend.players.single.stallOutput(const Duration(milliseconds: 180));
    engine.play();
    final watch = Stopwatch()..start();
    while (watch.elapsedMilliseconds < 150) {}
    engine.play();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(engine.state.value.isRefused, isFalse);
    expect(engine.state.value.playing, isTrue);
  });

  test('a file that breaks off fails where it was heard to', () async {
    final engine = await ready(broken);
    engine.play();
    await until(engine, (state) => state.phase == PlayerPhase.failed);
    expect(engine.state.value.error, isNotNull);
    expect(engine.state.value.buffered, isEmpty);
    expect(engine.position, lessThan(const Duration(milliseconds: 700)));
    expect(host.soundOutputs, isEmpty);
  });

  test('after the sound service was lost its players go on in new '
      'outputs', () async {
    final engine = await ready(voice);
    engine.play();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    backend.players.single.breakOutput();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final at = engine.position;
    arbiter.reset();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(engine.position, greaterThan(at));
    expect(engine.state.value.playing, isTrue);
  });

  test('hidden, one that is not for the background pauses and the others go '
      'on', () async {
    final binding = TestWidgetsFlutterBinding.instance;
    addTearDown(() {
      binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
    final behind = await ready(voice);
    final byDefault = await ready(
      voice,
      use: const PlayerEngineUse(hasPicture: false),
    );
    final infront = await ready(
      voice,
      use: const PlayerEngineUse(hasPicture: false, playsInBackground: false),
    );
    behind.play();
    byDefault.play();
    infront.play();
    binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(behind.state.value.playing, isTrue);
    expect(byDefault.state.value.playing, isTrue);
    expect(infront.state.value.playing, isFalse);
  });

  test('of several sources it takes the Ogg file', () async {
    sources[voice] = [
      source('song', mimeType: 'audio/mp4'),
      source('voice', mimeType: 'audio/ogg; codecs=opus'),
    ];
    final engine = await ready(voice);
    expect(engine.state.value.duration, const Duration(seconds: 12));
  });

  test('of several sources it takes what the table of its host sends '
      'here', () async {
    sources[voice] = [
      source('garbage', mimeType: 'audio/ogg'),
      source('voice', mimeType: 'audio/x-speech'),
    ];
    backend = open(
      const PcmOutput.silent(),
      table: const PlayerEngineTable([
        PlayerEngineRule(
          PlayerEngineKind.pcm,
          kinds: {SoundKind.voiceMessage},
          mimeTypes: {'audio/x-speech'},
        ),
        PlayerEngineRule(PlayerEngineKind.system),
      ]),
    );
    final engine = await ready(voice);
    expect(engine.state.value.duration, const Duration(seconds: 12));
  });

  test('a file that does not open is reported with what went wrong', () async {
    final events = RecordingDiagnostics.install();
    final engine = backend.create(garbage, use: PlayerEngineUse.sound)
      ..prepare();
    addTearDown(engine.dispose);
    await until(engine, (state) => state.phase == PlayerPhase.failed);
    expect(events.events, [
      isMpxEvent(
        level: MpxEventLevel.error,
        op: PlayerOp.fileNotOpened,
        error: isA<OggOpusFailed>(),
      ),
    ]);
    expect(events.events.single.stackTrace, isNotNull);
  });

  test('gives no frames', () async {
    final reader = backend.openFrames(voice);
    await expectLater(
      reader.frameAt(Duration.zero),
      throwsA(isA<VideoFrameFailed>()),
    );
    reader.release();
    expect(await reader.frameAt(Duration.zero), isNull);
  });

  test('its position only goes on through changes of speed', () async {
    final engine = await ready(voice);
    engine.play();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    var last = engine.position;
    // How far it was ahead of the sound that could have gone out meanwhile.
    var ahead = Duration.zero;
    final watch = Stopwatch()..start();
    var from = watch.elapsed;
    var before = 1.0;
    for (final speed in [1.5, 1.0, 2.0, 1.2, 2.5, 0.5, 1.0]) {
      engine.setSpeed(speed);
      final until = watch.elapsed + const Duration(milliseconds: 100);
      while (watch.elapsed < until) {
        final now = engine.position;
        final at = watch.elapsed;
        expect(now, greaterThanOrEqualTo(last), reason: 'at $speed');
        final over = now - last - (at - from) * math.max(speed, before);
        if (over > ahead) ahead = over;
        last = now;
        from = at;
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      before = speed;
    }
    // At most what was on its way out as the speed changed.
    expect(ahead, lessThan(const Duration(milliseconds: 60)));
    expect(last, greaterThan(const Duration(milliseconds: 700)));
  });
}
