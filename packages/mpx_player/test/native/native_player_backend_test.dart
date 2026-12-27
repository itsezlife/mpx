import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/native.dart';
import 'package:mpx_player/src/native/player_messages.g.dart';
import 'package:mpx_player/testing.dart';

import 'hardware_player.dart';
import 'simulated_host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const clip = MediaKey.remote('clip');
  const broken = MediaKey.remote('broken');

  late SimulatedHost host;
  late NativePlayerBackend backend;
  late List<String> published;
  late List<String> withdrawn;
  late List<BytesRequest> playlistRequests;

  PlayerSource sourceOf(String name, {String? codec}) => PlayerSource(
    RangedRequest(
      url: Uri.parse('https://media.example/$name'),
      cacheKey: BytesCacheKey(name),
    ),
    codec: codec,
  );

  NativePlayerBackend backendOver(
    SimulatedHost simulated, {
    Map<MediaKey, List<PlayerSource>>? sources,
    bool backgroundAudio = false,
    Stopwatch? clock,
    void Function()? Function(void Function() check)? watchdog,
    PreparedBuffer preparedBuffer = PreparedBuffer.standard,
    SoundArbiter? arbiter,
  }) {
    host = simulated;
    final made = NativePlayerBackend.over(
      host: simulated,
      publish: (request) async {
        published.add(request.cacheKey.value);
        return () async => withdrawn.add(request.cacheKey.value);
      },
      readerApi: 0x1000,
      loadPlaylist: (request) async {
        playlistRequests.add(request);
        return Uint8List.fromList('#EXTM3U'.codeUnits);
      },
      sourcesOf: (key) =>
          sources?[key] ??
          [
            sourceOf(switch (key) {
              MediaKey$Remote(:final id) => id,
              _ => 'other',
            }),
          ],
      backgroundAudio: backgroundAudio,
      preparedBuffer: preparedBuffer,
      receive: false,
      arbiter: arbiter,
      clock: clock,
      startWatchdog: watchdog == null
          ? null
          : (check) {
              watchdog(check);
              return _NoTimer();
            },
    );
    simulated.receiver = made.receiver;
    return made;
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  setUp(() {
    published = [];
    withdrawn = [];
    playlistRequests = [];
  });

  group('NativePlayerBackend over a simulated platform', () {
    PlayerEngineContract.run(() {
      backend = backendOver(SimulatedHost(unplayable: {'broken'}));
      addTearDown(backend.dispose);
      return PlayerEngineHarness(
        backend: backend,
        playable: clip,
        unplayable: broken,
        settle: settle,
      );
    });

    group('for sound alone', () {
      PlayerEngineContract.core(() {
        backend = backendOver(SimulatedHost(unplayable: {'broken'}));
        addTearDown(backend.dispose);
        return PlayerEngineHarness(
          backend: backend,
          playable: clip,
          unplayable: broken,
          use: PlayerEngineUse.sound,
          settle: settle,
        );
      });
    });
  });

  PlayerEngineContract.tap(() {
    final host = SimulatedHost();
    backend = backendOver(host);
    addTearDown(backend.dispose);
    return PlayerEngineHarness(
      backend: backend,
      playable: clip,
      unplayable: broken,
      settle: settle,
      sounds: (_) => host.sound(),
    );
  });

  group('NativePlayerBackend', () {
    setUp(() => backend = backendOver(SimulatedHost()));
    tearDown(() => backend.dispose());

    Future<PlayerEngine> ready(PlayerEngine engine) async {
      for (var i = 0; i < 20; i++) {
        if (engine.state.value.phase == PlayerPhase.ready) return engine;
        await settle();
      }
      fail('never ready: ${engine.state.value}');
    }

    group('the effect chain', () {
      tearDown(() => debugDefaultTargetPlatformOverride = null);
      final warm = AdjustPart(values: const {AdjustTool.warmth: 0.5});
      final curved = AdjustPart(
        curves: ToneCurves(red: ToneCurve(const [0.2, 0.3, 0.5, 0.7, 1])),
      );

      test('is there where the platform has a player', () async {
        for (final platform in TargetPlatform.values) {
          debugDefaultTargetPlatformOverride = platform;
          final has =
              platform == TargetPlatform.android ||
              platform == TargetPlatform.iOS ||
              platform == TargetPlatform.macOS;
          expect(backend.effects, has ? VideoTone.support : AdjustSupport.none);
          final engine = await ready(
            backend.create(clip, withEffects: true)..prepare(),
          );
          expect(host.live.single.settings.effects, has);
          engine.dispose();
          await settle();
        }
      });

      test('is not set up unless it is asked for', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        final engine = await ready(
          backend.create(clip)
            ..setAdjust(warm)
            ..prepare(),
        );
        engine.setAdjust(curved);

        expect(host.live.single.settings.effects, isFalse);
        expect(host.live.single.settings.tone, isNull);
        expect(host.calls, isNot(contains(startsWith('setTone'))));
        engine.dispose();
      });

      test('tells the frame the picture stands on', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        final engine = await ready(
          backend.create(clip, withEffects: true)..prepare(),
        );
        final player = host.live.single;
        expect(engine.state.value.standingAt, isNull);

        player
          ..standingAtUs = 33334
          ..report();
        expect(
          engine.state.value.standingAt,
          const Duration(microseconds: 33334),
        );

        player
          ..standingAtUs = null
          ..play();
        expect(engine.state.value.standingAt, isNull);
        engine.dispose();
      });

      test('starts with its values and takes new ones, each once', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        final engine = await ready(
          backend.create(clip, withEffects: true)
            ..setAdjust(warm)
            ..prepare(),
        );
        final player = host.live.single;
        expect(player.settings.tone!.values, VideoTone.of(warm)!.values);
        expect(player.settings.tone!.curves, isNull);

        engine
          ..setAdjust(warm)
          ..setAdjust(curved)
          ..setAdjust(curved);
        expect(host.calls.where((call) => call.startsWith('setTone')), [
          'setTone ${player.id}',
        ]);
        expect(player.tone!.curves, VideoTone.of(curved)!.curves);

        engine.setAdjust(null);
        expect(player.tone, isNull);
        engine.dispose();
      });

      test('takes a value changed while the player is created', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        final gate = host.createGate = Completer<void>();
        final engine = backend.create(clip, withEffects: true)
          ..setAdjust(warm)
          ..prepare();
        for (var i = 0; i < 5; i++) {
          await settle();
        }
        engine.setAdjust(curved);
        gate.complete();
        await ready(engine);

        expect(host.live.single.settings.tone!.curves, isNull);
        expect(host.live.single.tone!.curves, isNotNull);
        engine.dispose();
      });
    });

    test('publishes the source and withdraws it on dispose', () async {
      final engine = await ready(backend.create(clip)..prepare());

      expect(published, ['clip']);
      expect(host.calls, contains('create clip'));

      engine.dispose();
      await settle();
      await settle();

      expect(host.live, isEmpty);
      expect(withdrawn, ['clip']);
    });

    test('a local source plays its file in place: nothing is published and '
        'the platform gets its URL', () async {
      final file = Uri.parse('content://media/external/video/media/7');
      backend.dispose();
      backend = backendOver(
        SimulatedHost(),
        sources: {
          clip: [PlayerSource.local(file, mimeType: 'video/mp4')],
        },
      );
      final engine = await ready(backend.create(clip)..prepare());

      expect(published, isEmpty);
      final player = host.live.single;
      expect(player.source.fileUrl, file.toString());
      expect(PlayerSource.local(file).kind, PlayerSourceKind.local);

      engine.dispose();
      await settle();
      await settle();
      expect(withdrawn, isEmpty);
    });

    test(
      'sources may arrive later: a host that must look a file up first',
      () async {
        backend.dispose();
        backend = NativePlayerBackend.over(
          host: host = SimulatedHost(),
          publish: (request) async {
            published.add(request.cacheKey.value);
            return () async {};
          },
          readerApi: 0x1000,
          sourcesOf: (key) async {
            await settle();
            return [PlayerSource.local(Uri.file('/media/clip.mp4'))];
          },
          receive: false,
        );
        host.receiver = backend.receiver;
        await ready(backend.create(clip)..prepare());
        expect(host.live.single.source.fileUrl, 'file:///media/clip.mp4');
      },
    );

    test('a player is created with the prepared buffer: about 2 s and '
        '2 MiB ahead until it first plays', () async {
      await ready(backend.create(clip)..prepare());

      final settings = host.live.single.settings;
      expect(settings.preparedBufferMs, 2000);
      expect(settings.preparedBufferBytes, 2 * 1024 * 1024);
    });

    test('a backend without the cap lets every player buffer as it '
        'would', () async {
      final uncapped = backendOver(
        SimulatedHost(),
        preparedBuffer: PreparedBuffer.none,
      );
      addTearDown(uncapped.dispose);

      await ready(uncapped.create(clip)..prepare());

      expect(host.live.single.settings.preparedBufferMs, 0);
      expect(host.live.single.settings.preparedBufferBytes, 0);
    });

    test('a volume over a time is one call, not one per step', () async {
      final engine = await ready(backend.create(clip)..prepare());
      final id = host.live.single.id;
      host.calls.clear();

      engine
        ..play()
        ..setVolume(0.05, over: const Duration(milliseconds: 500));
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(host.calls, ['setVolume $id 0.05 500']);
      expect(engine.state.value.volume, 0.05);
    });

    test('the samples of its sound, from 16 bits', () async {
      final heard = <Float32List>[];
      final engine =
          await ready(
                backend.create(
                  clip,
                  use: const PlayerEngineUse(
                    hasPicture: false,
                    tapsSound: true,
                  ),
                )..prepare(),
              )
              as SoundTapEngine;
      engine
        ..tapSound(
          PlayerSoundTap(
            every: const Duration(milliseconds: 64),
            samples: 1024,
            onSound: heard.add,
          ),
        )
        ..play();
      final player = host.live.single;
      expect(host.calls, contains('setSoundTap ${player.id} 1024 64'));
      host.receiver.onSound(
        player.id,
        Uint8List.fromList([0x00, 0x40, 0x00, 0x80, 0xff, 0x7f]),
      );
      expect(heard.single, [.5, -1, closeTo(1, .0001)]);
      engine.tapSound(null);
      expect(host.calls.last, 'setSoundTap ${player.id} 0 0');
    });

    test('the sound goes to the device it is sent to, also one named '
        'before', () async {
      final engine = await ready(
        backend.create(clip, use: PlayerEngineUse.sound)
          ..setOutput(const SoundOutput.device('usb'))
          ..prepare(),
      );
      final player = host.live.single;
      expect(player.outputDevice, 'usb');

      engine.setOutput(const SoundOutput.earpiece());
      expect(player.outputDevice, isNull);
      expect(host.calls.where((call) => call.startsWith('setOutput')), [
        'setOutputDevice ${player.id} usb',
        'setOutputDevice ${player.id} null',
      ]);
    });

    test('wishes made while the platform creates are caught up', () async {
      final gate = host.createGate = Completer<void>();
      final engine = backend.create(clip)..prepare();
      await settle();
      engine
        ..play()
        ..setSpeed(2)
        ..setVolume(0.5)
        ..setLooping(looping: true)
        ..seekTo(const Duration(seconds: 7));
      gate.complete();
      await ready(engine);

      final player = host.live.single;
      expect(player.playing, isTrue);
      expect(player.speed, 2);
      expect(player.volume, 0.5);
      expect(player.looping, isTrue);
      expect(player.positionUs, 7000000);
      // It plays from there.
      expect(engine.position, greaterThanOrEqualTo(const Duration(seconds: 7)));
      expect(engine.position, lessThan(const Duration(seconds: 8)));
    });

    test(
      'disposing while the platform creates disposes what it made',
      () async {
        final gate = host.createGate = Completer<void>();
        final engine = backend.create(clip)..prepare();
        await settle();
        engine.dispose();
        gate.complete();
        await settle();
        await settle();

        expect(host.live, isEmpty);
        expect(withdrawn, ['clip']);
      },
    );

    test('the playhead moves between reports at the speed set', () async {
      final engine = await ready(backend.create(clip)..prepare());
      engine
        ..setSpeed(2)
        ..play();
      await settle();
      final before = engine.position;
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(
        engine.position - before,
        greaterThanOrEqualTo(const Duration(milliseconds: 100)),
      );
      engine.pause();
      final paused = engine.position;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(engine.position, paused);
    });

    test('a seek reads at its target until the platform reports it', () async {
      final engine = await ready(backend.create(clip)..prepare());
      host.live.single.disposed = true; // stops reporting
      engine.seekTo(const Duration(seconds: 5));

      expect(engine.position, const Duration(seconds: 5));
    });
  });

  group('the playhead between reports', () {
    late _ManualClock clock;

    setUp(() {
      clock = _ManualClock();
      backend = backendOver(
        SimulatedHost()..now = () => clock.elapsedMicroseconds,
        clock: clock,
      );
    });
    tearDown(() => backend.dispose());

    Future<PlayerEngine> playing({double speed = 1}) async {
      final engine = backend.create(clip)..prepare();
      for (var i = 0; i < 20; i++) {
        if (engine.state.value.phase == PlayerPhase.ready) break;
        await settle();
      }
      engine
        ..setSpeed(speed)
        ..play();
      await settle();
      return engine;
    }

    // Runs 3 s of 60 Hz frames over [engine], the platform reporting every
    // 500 ms a position that runs at [drift] times the speed set (a player
    // behind or ahead of the clock); returns the playhead of every frame and
    // the platform's position at it.
    Future<List<(Duration, Duration)>> run(
      PlayerEngine engine, {
      required double speed,
      required double drift,
    }) async {
      final player = host.live.single;
      final start = player.positionUs;
      final frames = <(Duration, Duration)>[];
      for (var frame = 1; frame <= 180; frame++) {
        clock.advance(const Duration(microseconds: 16667));
        final wallUs = clock.elapsed.inMicroseconds;
        final platformUs = start + (wallUs * speed * drift).round();
        if (frame % 30 == 0) {
          player
            ..positionUs = platformUs
            ..report();
          await settle();
        }
        frames.add((engine.position, Duration(microseconds: platformUs)));
      }
      return frames;
    }

    for (final speed in [0.5, 1.0, 2.0]) {
      for (final drift in [0.9, 1.1]) {
        test('at ${speed}x, against a platform ${drift}x the clock, it never '
            'steps back and stays near the platform', () async {
          final engine = await playing(speed: speed);
          final frames = await run(engine, speed: speed, drift: drift);

          for (var i = 1; i < frames.length; i++) {
            expect(
              frames[i].$1,
              greaterThanOrEqualTo(frames[i - 1].$1),
              reason: 'frame $i',
            );
            // No frame jumps more than a frame and a half at twice the speed.
            expect(
              frames[i].$1 - frames[i - 1].$1,
              lessThanOrEqualTo(
                Duration(microseconds: (16667 * speed * 3).round()),
              ),
              reason: 'frame $i',
            );
          }
          for (final (shown, platform) in frames.skip(30)) {
            expect(
              (shown - platform).abs(),
              lessThan(Duration(milliseconds: (100 * speed).round() + 20)),
            );
          }
        });
      }
    }

    // A platform that takes a speed change [lateMs] after it was asked for
    // (a player whose audio pipeline runs at the old speed a while), at
    // [from]x then [to]x: 1 s, the change, 2 s more, reporting every 100 ms.
    // Returns the playhead of every 60 Hz frame and the platform's position.
    Future<List<(Duration, Duration)>> change(
      PlayerEngine engine, {
      required double from,
      required double to,
      required int lateMs,
    }) async {
      final player = host.live.single;
      var platformUs = player.positionUs.toDouble();
      var rate = from;
      Duration? changedAt;
      final frames = <(Duration, Duration)>[];
      for (var frame = 1; frame <= 180; frame++) {
        clock.advance(const Duration(microseconds: 16667));
        // The frame that just passed played at the rate before this one.
        platformUs += 16667 * rate;
        if (frame == 60) {
          engine.setSpeed(to);
          changedAt = clock.elapsed;
        }
        if (changedAt != null &&
            clock.elapsed - changedAt >= Duration(milliseconds: lateMs)) {
          rate = to;
        }
        player.positionUs = platformUs.round();
        if (frame % 6 == 0) {
          player.report();
          await settle();
        }
        frames.add((
          engine.position,
          Duration(microseconds: platformUs.round()),
        ));
      }
      return frames;
    }

    for (final (from, to) in [(2.0, 0.2), (0.2, 2.0), (1.0, 1.5)]) {
      for (final lateMs in [0, 500]) {
        test('${from}x to ${to}x, taken $lateMs ms late: it follows the '
            'player, never back, never by a step', () async {
          final engine = await playing(speed: from);
          final frames = await change(
            engine,
            from: from,
            to: to,
            lateMs: lateMs,
          );
          final fastest = from > to ? from : to;
          // A frame at twice the fastest rate, and a hair.
          final step = Duration(
            microseconds: (16667 * fastest * 2).round() + 500,
          );

          for (var i = 1; i < frames.length; i++) {
            final moved = frames[i].$1 - frames[i - 1].$1;
            expect(moved, greaterThanOrEqualTo(Duration.zero), reason: '$i');
            expect(moved, lessThanOrEqualTo(step), reason: 'frame $i');
          }
          // A player that takes the speed late is followed from the second
          // report after the change: off by what the two rates part by over
          // two report intervals at most, then back on course.
          final delta = (from - to).abs();
          final bound = lateMs == 0
              ? Duration(milliseconds: (20 * fastest).round() + 10)
              : Duration(
                  milliseconds: (200 * delta + 40 * fastest).round() + 25,
                );
          for (final (i, (shown, platform)) in frames.indexed.skip(12)) {
            expect((shown - platform).abs(), lessThan(bound), reason: '$i');
          }
          if (lateMs == 0) {
            // At the new rate within 150 ms of the change (frame 60).
            for (var i = 69; i < frames.length; i++) {
              final moved = frames[i].$1 - frames[i - 1].$1;
              expect(
                moved.inMicroseconds,
                closeTo(16667 * to, 16667 * to * 0.25 + 50),
                reason: 'frame $i',
              );
            }
          }
          // A player that took the speed at once is followed closely; one
          // that took it late leaves an error the playhead makes up gently.
          if (lateMs == 0) {
            for (final (shown, platform) in frames.skip(frames.length - 12)) {
              expect(
                (shown - platform).abs(),
                lessThan(Duration(milliseconds: (20 * fastest).round() + 5)),
                reason: 'settled',
              );
            }
          }
        });
      }
    }

    // Runs [engine] at [from]x for 1 s, then [to]x for 2 s, the platform
    // taking the change at once and its reports arriving 20 to 60 ms after
    // they were read (a busy main thread). Returns the playhead per frame.
    Future<List<Duration>> delayed(
      PlayerEngine engine, {
      required double from,
      required double to,
    }) async {
      final player = host.live.single;
      var platformUs = player.positionUs.toDouble();
      var rate = from;
      final frames = <Duration>[];
      for (var frame = 1; frame <= 180; frame++) {
        clock.advance(const Duration(microseconds: 16667));
        platformUs += 16667 * rate;
        if (frame == 60) {
          engine.setSpeed(to);
          rate = to;
        }
        if (frame % 6 == 0) {
          // Read some time ago, arriving now.
          final lateUs = 20000 + (frame * 7919) % 40000;
          player.positionUs = (platformUs - lateUs * rate).round();
          host.now = () => clock.elapsedMicroseconds - lateUs;
          player.report();
          await settle();
        }
        frames.add(engine.position);
      }
      return frames;
    }

    for (final (from, to) in [(2.0, 1.0), (2.0, 1.5), (1.0, 2.0)]) {
      test('${from}x to ${to}x with reports arriving late: no burst and no '
          'stall', () async {
        final engine = await playing(speed: from);
        final frames = await delayed(engine, from: from, to: to);

        for (var i = 13; i < frames.length; i++) {
          final rateNow = i < 60 ? from : to;
          final steady = 16667 * rateNow;
          final moved = (frames[i] - frames[i - 1]).inMicroseconds;
          expect(moved, greaterThan(0), reason: 'a stall at frame $i');
          expect(
            moved,
            lessThanOrEqualTo((steady * 1.3).round() + 1),
            reason: 'a burst at frame $i',
          );
        }
      });
    }

    group('over a player as it really reports', () {
      const frame = Duration(microseconds: 8333);

      // Runs [time] of 120 Hz frames; the playhead of each and the sound's.
      Future<List<(Duration, Duration)>> run(
        PlayerEngine engine,
        HardwarePlayer hardware,
        Duration time,
      ) async {
        final frames = <(Duration, Duration)>[
          (engine.position, hardware.heard),
        ];
        for (var at = Duration.zero; at < time; at += frame) {
          clock.advance(frame);
          hardware.advance(frame);
          frames.add((engine.position, hardware.heard));
        }
        return frames;
      }

      void expectForward(List<(Duration, Duration)> frames, String reason) {
        for (final (i, (shown, _)) in frames.indexed.skip(1)) {
          expect(
            shown,
            greaterThanOrEqualTo(frames[i - 1].$1),
            reason: '$reason, frame $i',
          );
        }
      }

      for (final speed in [1.0, 2.0]) {
        test('at ${speed}x it never goes back, from a start and from a seek, '
            'and keeps an even pace once it sounds', () async {
          for (var seed = 0; seed < 40; seed++) {
            backend.dispose();
            clock = _ManualClock();
            backend = backendOver(SimulatedHost(), clock: clock);
            final engine = await playing(speed: speed);
            final hardware = HardwarePlayer(host, host.live.single, seed: seed)
              ..startAt(0);

            final started = await run(
              engine,
              hardware,
              const Duration(seconds: 3),
            );
            expectForward(started, 'seed $seed, started');

            const to = Duration(milliseconds: 11950);
            engine.seekTo(to);
            await settle();
            hardware.startAt(to.inMicroseconds);
            final sought = await run(
              engine,
              hardware,
              const Duration(seconds: 3),
            );
            expectForward(sought, 'seed $seed, sought');

            for (final frames in [started, sought]) {
              for (var i = 100; i < frames.length; i++) {
                expect(
                  (frames[i].$1 - frames[i - 1].$1).inMicroseconds,
                  inInclusiveRange(
                    (8333 * speed * 0.7).round(),
                    (8333 * speed * 1.3).round(),
                  ),
                  reason: 'seed $seed, the pace at frame $i',
                );
                expect(
                  (frames[i].$1 - frames[i].$2).abs(),
                  lessThan(const Duration(milliseconds: 60) * speed),
                  reason: 'seed $seed, frame $i',
                );
              }
            }
          }
        });
      }

      // Its loop sleeps while the output has enough, a quarter of a second at a
      // time, and what it reads stands meanwhile: two reports say the same, the
      // next is a step ahead.
      for (final speed in [1.0, 2.0]) {
        test('at ${speed}x a player that looks where it is four times a second '
            'is shown to go on at every frame', () async {
          for (var seed = 0; seed < 20; seed++) {
            backend.dispose();
            clock = _ManualClock();
            backend = backendOver(SimulatedHost(), clock: clock);
            final engine = await playing(speed: speed);
            final hardware = HardwarePlayer(
              host,
              host.live.single,
              seed: seed,
              tellsStart: true,
              latencyMs: 0,
              turnsEvery: const Duration(milliseconds: 248),
              goesOnBetween: false,
            )..startAt(0);
            final frames = await run(
              engine,
              hardware,
              const Duration(seconds: 5),
            );
            for (var i = 120; i < frames.length; i++) {
              expect(
                (frames[i].$1 - frames[i - 1].$1).inMicroseconds,
                inInclusiveRange(
                  (8333 * speed * 0.7).round(),
                  (8333 * speed * 1.3).round(),
                ),
                reason: 'seed $seed, the pace at frame $i',
              );
              expect(
                (frames[i].$1 - frames[i].$2).abs(),
                lessThan(const Duration(milliseconds: 250) * speed),
                reason: 'seed $seed, frame $i',
              );
            }
          }
        });
      }

      test(
        'a build with diagnostics tells once a second how it reports',
        () async {
          final lines = <String>[];
          final sink = PlayerDiagnostics.sink;
          PlayerDiagnostics.enabled = true;
          PlayerDiagnostics.sink = lines.add;
          addTearDown(() {
            PlayerDiagnostics.enabled = false;
            PlayerDiagnostics.sink = sink;
          });
          final engine = await playing();
          final hardware = HardwarePlayer(
            host,
            host.live.single,
            seed: 1,
            tellsStart: true,
            latencyMs: 0,
            turnsEvery: const Duration(milliseconds: 248),
            goesOnBetween: false,
          )..startAt(0);
          await run(engine, hardware, const Duration(seconds: 5));
          final paces = lines.where((line) => line.contains('pace:')).toList();
          expect(paces, hasLength(inInclusiveRange(3, 5)));
          expect(paces.last, matches(r'pace: \d+ reports, [1-9]\d* repeat'));
        },
      );

      // What every row, bar and word reads.
      test('the position of a slot never goes back while its item plays, but '
          'by a seek', () async {
        for (var seed = 0; seed < 20; seed++) {
          backend.dispose();
          clock = _ManualClock();
          backend = backendOver(SimulatedHost(), clock: clock);
          final sounds = SoundPolicies.of(SoundPlatform.desktop);
          final player = PolicySharedPlayer(
            backends: PlayerBackends(
              table: PlayerEngineTable.$Android,
              backends: {PlayerEngineKind.system: backend},
            ),
            arbiter: PolicySoundArbiter(
              policy: sounds,
              hands: FakeSoundHands(),
            ),
            policy: SharedPlayerPolicy.of(SoundPlatform.desktop),
            routes: sounds.routes,
            transfers: FakeTrackedTransfers(),
          );
          player.play(
            const PlaybackItem(
              key: PlaybackItemKey('chat', 'voice'),
              kind: SoundKind.voiceMessage,
              mimeType: 'audio/ogg',
              media: clip,
              duration: Duration(seconds: 20),
            ),
          );
          final slot = player.voice;
          for (
            var i = 0;
            i < 50 && slot.state.value is! PlaybackSlotState$Playing;
            i++
          ) {
            await settle();
          }
          expect(slot.state.value, isA<PlaybackSlotState$Playing>());
          final hardware = HardwarePlayer(host, host.live.single, seed: seed)
            ..startAt(0);

          Future<void> playsOn(Duration from, String reason) async {
            var last = from;
            for (var i = 0; i < 360; i++) {
              clock.advance(frame);
              hardware.advance(frame);
              if (i % 12 == 0) await settle();
              expect(
                slot.position,
                greaterThanOrEqualTo(last),
                reason: 'seed $seed, $reason, frame $i',
              );
              last = slot.position;
            }
            expect(last, greaterThan(from + const Duration(seconds: 2)));
          }

          await playsOn(Duration.zero, 'started');
          for (final to in const [
            Duration(milliseconds: 14950),
            Duration(milliseconds: 6950),
          ]) {
            slot.seekTo(to);
            await settle();
            hardware.startAt(to.inMicroseconds);
            await playsOn(to, 'sought to $to');
          }
          player.dispose();
          await settle();
        }
      });

      test('one that says when its sound starts is never ahead of it, and '
          'does not stand once it went', () async {
        for (var seed = 0; seed < 40; seed++) {
          backend.dispose();
          clock = _ManualClock();
          backend = backendOver(SimulatedHost(), clock: clock);
          final engine = await playing();
          final hardware = HardwarePlayer(
            host,
            host.live.single,
            seed: seed,
            tellsStart: true,
          );
          const to = Duration(milliseconds: 11950);
          engine.seekTo(to);
          await settle();
          host.live.single
            ..isPausedAhead = true
            ..report();
          hardware.startAt(to.inMicroseconds);

          final frames = await run(
            engine,
            hardware,
            const Duration(seconds: 2),
          );
          expectForward(frames, 'seed $seed');
          final went = frames.indexWhere((frame) => frame.$1 > to);
          for (final (i, (shown, heard)) in frames.indexed) {
            expect(
              shown - heard,
              lessThan(Duration(milliseconds: i < 100 ? 30 : 60)),
              reason: 'seed $seed, ahead at frame $i',
            );
            if (i <= went) continue;
            expect(
              (shown - frames[i - 1].$1).inMicroseconds,
              inInclusiveRange(8333 * 0.7, 8333 * 1.3),
              reason: 'seed $seed, the pace at frame $i',
            );
          }
        }
      });

      test('it waits where it is while the sound stands to settle', () async {
        for (var seed = 0; seed < 40; seed++) {
          backend.dispose();
          clock = _ManualClock();
          backend = backendOver(SimulatedHost(), clock: clock);
          final engine = await playing();
          final hardware = HardwarePlayer(
            host,
            host.live.single,
            seed: seed,
            standsToSettle: true,
          )..startAt(0);

          final frames = await run(
            engine,
            hardware,
            const Duration(seconds: 3),
          );
          expectForward(frames, 'seed $seed');
          expect(
            (frames.last.$1 - frames.last.$2).abs(),
            lessThan(const Duration(milliseconds: 40)),
            reason: 'seed $seed',
          );
        }
      });

      test('out of bytes it waits where it is shown, and goes on from '
          'there', () async {
        final engine = await playing();
        final player = host.live.single;
        clock.advance(const Duration(milliseconds: 100));
        player
          ..positionUs = 100000
          ..report();
        clock.advance(const Duration(milliseconds: 90));
        final shown = engine.position;
        expect(shown, const Duration(milliseconds: 190));

        player
          ..positionUs = 120000
          ..phase = NativePlayerPhase.buffering
          ..report();
        expect(engine.position, shown);
        clock.advance(const Duration(seconds: 2));
        expect(engine.position, shown);
        player
          ..phase = NativePlayerPhase.ready
          ..report();
        expect(engine.position, shown);
        clock.advance(const Duration(milliseconds: 100));
        expect(engine.position, greaterThan(shown));
      });
    });

    test('speed changes (1x, 2x, 0.2x, 0.5x) never fail the engine on '
        'their own', () async {
      final engine = await playing();
      final player = host.live.single;
      var platformUs = player.positionUs.toDouble();
      var rate = 1.0;
      for (final (frame, speed) in [(30, 2.0), (90, 0.2), (150, 0.5)]) {
        while (clock.elapsed < Duration(microseconds: frame * 16667)) {
          clock.advance(const Duration(microseconds: 16667));
          platformUs += 16667 * rate;
          player.positionUs = platformUs.round();
          if (clock.elapsedMicroseconds ~/ 16667 % 6 == 0) {
            player.report();
            await settle();
          }
          expect(engine.position.isNegative, isFalse);
        }
        engine.setSpeed(speed);
        rate = speed;
        await settle();
      }
      engine.pause();
      await settle();

      expect(engine.state.value.phase, PlayerPhase.ready);
      expect(engine.state.value.error, isNull);
      expect(engine.state.value.speed, 0.5);
    });

    group('a player that stops without a word', () {
      late void Function() check;

      setUp(() {
        backend.dispose();
        backend = backendOver(
          SimulatedHost()..now = () => clock.elapsedMicroseconds,
          clock: clock,
          watchdog: (run) {
            check = run;
            return null;
          },
        );
      });

      test('reporting playing while its position stands still fails, saying '
          'so', () async {
        final engine = await playing();
        final player = host.live.single;
        for (var i = 0; i < 40; i++) {
          clock.advance(const Duration(milliseconds: 100));
          player.report();
          await settle();
          check();
        }

        expect(engine.state.value.phase, PlayerPhase.failed);
        expect(
          '${engine.state.value.error}',
          allOf(contains('stopped'), contains('$clip')),
        );
      });

      test('falling silent while it plays fails too', () async {
        final engine = await playing();
        clock.advance(const Duration(seconds: 4));
        check();

        expect(engine.state.value.phase, PlayerPhase.failed);
        expect('${engine.state.value.error}', contains('no report'));
      });

      test('a paused player, or one that moves, is left alone', () async {
        final engine = await playing();
        final player = host.live.single;
        for (var i = 0; i < 40; i++) {
          clock.advance(const Duration(milliseconds: 100));
          player
            ..positionUs += 100000
            ..report();
          await settle();
          check();
        }
        engine.pause();
        await settle();
        clock.advance(const Duration(seconds: 10));
        check();

        expect(engine.state.value.phase, PlayerPhase.ready);
      });
    });

    test('a player that says it plays a while before it moves is followed '
        'from its first step', () async {
      final engine = await playing();
      final player = host.live.single;
      // It reports playing and stands: the sound is still starting.
      for (var i = 0; i < 2; i++) {
        clock.advance(const Duration(milliseconds: 5));
        player.report();
        await settle();
      }
      clock.advance(const Duration(milliseconds: 150));
      player
        ..positionUs = 100000
        ..report();
      await settle();
      expect(engine.position, const Duration(milliseconds: 100));

      clock.advance(const Duration(milliseconds: 60));
      expect(engine.position, const Duration(milliseconds: 160));
      player
        ..positionUs = 160000
        ..playing = false
        ..report();
      await settle();
      expect(engine.position, const Duration(milliseconds: 160));
    });

    test('a seek still jumps, back as well', () async {
      final engine = await playing();
      clock.advance(const Duration(seconds: 3));
      host.live.single
        ..positionUs = 3000000
        ..report();
      await settle();

      engine.seekTo(const Duration(seconds: 1));
      await settle();

      expect(engine.position, const Duration(seconds: 1));
      clock.advance(const Duration(milliseconds: 100));
      expect(engine.position, const Duration(seconds: 1, milliseconds: 100));
    });

    test('a loop that wraps to the start jumps there', () async {
      final engine = await playing();
      engine.setLooping(looping: true);
      await settle();
      final player = host.live.single;
      clock.advance(const Duration(milliseconds: 100));
      player
        ..positionUs = SimulatedHost.durationUs - 50000
        ..report();
      await settle();
      clock.advance(const Duration(milliseconds: 100));
      player
        ..positionUs = 50000
        ..report();
      await settle();

      expect(engine.position, const Duration(milliseconds: 50));
    });

    test('a pause stops it where the platform says', () async {
      final engine = await playing();
      clock.advance(const Duration(seconds: 1));
      host.live.single
        ..positionUs = 900000
        ..playing = false
        ..report();
      await settle();

      expect(engine.position, const Duration(milliseconds: 900));
      clock.advance(const Duration(seconds: 1));
      expect(engine.position, const Duration(milliseconds: 900));
    });
  });

  group('under the arbiter of the host', () {
    late FakeSoundArbiter arbiter;
    setUp(() {
      arbiter = FakeSoundArbiter();
      backend = backendOver(
        SimulatedHost(),
        arbiter: arbiter,
        clock: Stopwatch(),
      );
    });
    tearDown(() => backend.dispose());

    Future<void> settled() async {
      for (var i = 0; i < 20; i++) {
        await settle();
      }
    }

    test('it is the one of a pool without its own', () {
      expect(backend.arbiter, same(arbiter));
    });

    test('after the sound service was lost an engine goes on in a new '
        'player', () async {
      final engine = backend.create(clip)
        ..setSpeed(1.5)
        ..prepare();
      final idle = backend.create(broken);
      await settled();
      engine
        ..play()
        ..seekTo(const Duration(seconds: 7));
      await settled();
      final before = host.live.single;

      arbiter.reset();
      await settled();
      final after = host.live.single;
      expect(after, isNot(same(before)));
      expect(after.settings.startAtUs, 7000000);
      expect(after.settings.playing, isTrue);
      expect(after.settings.speed, 1.5);
      expect(engine.state.value.phase, PlayerPhase.ready);
      expect(engine.state.value.playing, isTrue);
      expect(engine.position, const Duration(seconds: 7));
      expect(idle.state.value.phase, PlayerPhase.idle);
    });

    test('once disposed it hears of no reset', () async {
      backend.create(clip).prepare();
      await settled();
      backend.dispose();
      arbiter.reset();
      await settled();
      expect(host.live, isEmpty);
    });
  });

  group('decoder failure', () {
    test('a codec whose decoder fails moves to the next source', () async {
      backend = backendOver(
        SimulatedHost(
          brokenCodecs: {'video/av01'},
          codecOf: {'clip-av1': 'video/av01', 'clip-avc': 'video/avc'},
        ),
        sources: {
          clip: [
            sourceOf('clip-av1', codec: 'video/av01'),
            sourceOf('clip-avc', codec: 'video/avc'),
          ],
        },
      );
      addTearDown(backend.dispose);
      final engine = backend.create(clip)..prepare();
      for (var i = 0; i < 20; i++) {
        await settle();
      }

      expect(engine.state.value.phase, PlayerPhase.ready);
      expect(published, ['clip-av1', 'clip-avc']);
      expect(withdrawn, ['clip-av1']);

      // The next engine skips the codec that failed here.
      final next = backend.create(clip)..prepare();
      for (var i = 0; i < 20; i++) {
        await settle();
      }
      expect(next.state.value.phase, PlayerPhase.ready);
      expect(published.last, 'clip-avc');
      expect(published.where((key) => key == 'clip-av1'), hasLength(1));
    });

    test('a codec the probe says failed before is skipped', () async {
      backend = backendOver(
        SimulatedHost(
          probeResult: NativeDeviceProbe(
            lowRam: false,
            totalMemoryBytes: 0,
            cpuCount: 0,
            memoryClassMb: 0,
            decoders: [],
            containers: [],
            failedCodecs: ['video/av01'],
          ),
        ),
        sources: {
          clip: [
            sourceOf('clip-av1', codec: 'video/av01'),
            sourceOf('clip-avc', codec: 'video/avc'),
          ],
        },
      );
      addTearDown(backend.dispose);
      backend.create(clip).prepare();
      for (var i = 0; i < 10; i++) {
        await settle();
      }

      expect(published, ['clip-avc']);
    });

    test('a container the platform does not open is skipped', () async {
      backend = backendOver(
        SimulatedHost(
          probeResult: NativeDeviceProbe(
            lowRam: false,
            totalMemoryBytes: 0,
            cpuCount: 0,
            memoryClassMb: 0,
            decoders: [],
            containers: ['video/mp4'],
            failedCodecs: [],
          ),
        ),
        sources: {
          clip: [
            PlayerSource(
              RangedRequest(
                url: Uri.parse('https://media.example/clip.webm'),
                cacheKey: const BytesCacheKey('clip-webm'),
              ),
              mimeType: 'video/webm',
            ),
            sourceOf('clip-mp4'),
          ],
        },
      );
      addTearDown(backend.dispose);
      backend.create(clip).prepare();
      for (var i = 0; i < 10; i++) {
        await settle();
      }

      expect(published, ['clip-mp4']);
    });

    test('no playable source fails the engine', () async {
      backend = backendOver(SimulatedHost(), sources: {clip: []});
      addTearDown(backend.dispose);
      final engine = backend.create(clip)..prepare();
      for (var i = 0; i < 10; i++) {
        await settle();
      }

      expect(engine.state.value.phase, PlayerPhase.failed);
      expect(
        '${engine.state.value.error}',
        allOf(contains('No source'), contains('$clip')),
      );
    });

    test('a failure the platform reports says it came from the platform '
        'player, with its reason', () async {
      backend = backendOver(SimulatedHost(unplayable: {'clip'}));
      addTearDown(backend.dispose);
      final engine = backend.create(clip)..prepare();
      for (var i = 0; i < 10; i++) {
        await settle();
      }

      expect(engine.state.value.phase, PlayerPhase.failed);
      expect(
        '${engine.state.value.error}',
        allOf(
          contains('platform player'),
          contains('$clip'),
          contains('cannot open'),
        ),
      );
    });

    test('a decoder that would not start for a playable format is a busy '
        'decoder, not a failed codec', () async {
      backend = backendOver(SimulatedHost(decoderBusy: {'clip'}));
      addTearDown(backend.dispose);
      final engine = backend.create(clip)..prepare();
      for (var i = 0; i < 10; i++) {
        await settle();
      }

      expect(engine.state.value.phase, PlayerPhase.failed);
      expect(engine.state.value.error, isA<PlayerDecoderBusy>());
    });

    test('a platform that cannot make a player fails the engine, saying '
        'so', () async {
      backend = backendOver(
        SimulatedHost()..createError = StateError('no surface'),
      );
      addTearDown(backend.dispose);
      final engine = backend.create(clip)..prepare();
      for (var i = 0; i < 10; i++) {
        await settle();
      }

      expect(engine.state.value.phase, PlayerPhase.failed);
      expect(
        '${engine.state.value.error}',
        allOf(contains('Opening'), contains('$clip'), contains('no surface')),
      );
    });

    test('a decoder that fails on every source ends in a failure naming '
        'them', () async {
      backend = backendOver(
        SimulatedHost(
          codecOf: {'clip-a': 'avc', 'clip-b': 'hevc'},
          brokenCodecs: {'avc', 'hevc'},
        ),
        sources: {
          clip: [
            sourceOf('clip-a', codec: 'avc'),
            sourceOf('clip-b', codec: 'hevc'),
          ],
        },
      );
      addTearDown(backend.dispose);
      final engine = backend.create(clip)..prepare();
      for (var i = 0; i < 20; i++) {
        await settle();
      }

      expect(engine.state.value.phase, PlayerPhase.failed);
      expect(
        '${engine.state.value.error}',
        allOf(contains('No source'), contains('avc'), contains('hevc')),
      );
    });
  });

  group('HLS', () {
    const streamKey = BytesCacheKey('clip-hls');
    final master = Uri.parse('https://media.example/clip/master.m3u8');
    const segment = 'https://media.example/clip/720p/seg-1.ts';
    final hls = PlayerSource.hls(
      RangedRequest(
        url: master,
        cacheKey: streamKey,
        headers: const {'Authorization': 'Bearer t'},
      ),
    );

    Future<SimulatedPlayer> created() async {
      for (var i = 0; i < 20; i++) {
        if (host.live.isNotEmpty) return host.live.single;
        await settle();
      }
      fail('no platform player');
    }

    test('the platform player opens the playlist URL, nothing is published '
        'up front', () async {
      backend = backendOver(
        SimulatedHost(),
        sources: {
          clip: [hls],
        },
      );
      addTearDown(backend.dispose);
      backend.create(clip).prepare();

      final player = await created();

      expect(player.source.playlistUrl, master.toString());
      expect(player.source.streamId, isNotNull);
      expect(published, isEmpty);
    });

    test('a playlist is resolved through the cache under the stream key, '
        'revalidated by HTTP rules', () async {
      backend = backendOver(
        SimulatedHost(),
        sources: {
          clip: [hls],
        },
      );
      addTearDown(backend.dispose);
      backend.create(clip).prepare();
      final player = await created();

      final part = await host.receiver.openStreamPart(
        player.source.streamId!,
        master.toString(),
        true,
      );

      expect(String.fromCharCodes(part.bytes!), '#EXTM3U');
      expect(part.cacheKey, isNull);
      final request = playlistRequests.single;
      expect(request.url, master.toString());
      expect(request.cacheKey, BytesCacheKey.within(streamKey, '$master'));
      expect(request.revalidation, RevalidationPolicy.http);
      expect(request.headers, {'Authorization': 'Bearer t'});
      expect(published, isEmpty);
    });

    test('a segment is published under the stream key and withdrawn when the '
        'platform closes it', () async {
      backend = backendOver(
        SimulatedHost(),
        sources: {
          clip: [hls],
        },
      );
      addTearDown(backend.dispose);
      backend.create(clip).prepare();
      final player = await created();
      final key = BytesCacheKey.within(streamKey, segment).value;

      final part = await host.receiver.openStreamPart(
        player.source.streamId!,
        segment,
        false,
      );

      expect(part.cacheKey, key);
      expect(part.bytes, isNull);
      expect(published, [key]);

      host.receiver.closeStreamPart(part.partId);
      await settle();
      expect(withdrawn, [key]);
    });

    test('disposing the engine withdraws the segments still open and refuses '
        'new parts', () async {
      backend = backendOver(
        SimulatedHost(),
        sources: {
          clip: [hls],
        },
      );
      addTearDown(backend.dispose);
      final engine = backend.create(clip)..prepare();
      final player = await created();
      final stream = player.source.streamId!;
      await host.receiver.openStreamPart(stream, segment, false);

      engine.dispose();
      await settle();
      await settle();

      expect(withdrawn, [BytesCacheKey.within(streamKey, segment).value]);
      await expectLater(
        host.receiver.openStreamPart(stream, segment, false),
        throwsStateError,
      );
    });

    test('a platform that opens progressive files only moves to the next '
        'source', () async {
      backend = backendOver(
        SimulatedHost(
          probeResult: NativeDeviceProbe(
            lowRam: false,
            totalMemoryBytes: 0,
            cpuCount: 0,
            memoryClassMb: 0,
            decoders: [],
            containers: ['video/mp4', 'video/quicktime'],
            failedCodecs: [],
          ),
        ),
        sources: {
          clip: [hls, sourceOf('clip-mp4')],
        },
      );
      addTearDown(backend.dispose);
      backend.create(clip).prepare();
      final player = await created();

      expect(player.source.playlistUrl, isNull);
      expect(published, ['clip-mp4']);
    });

    test('an HLS source names its kind and the HLS MIME type', () {
      expect(hls.kind, PlayerSourceKind.hls);
      expect(hls.mimeType, PlayerSource.hlsMimeType);
      expect(sourceOf('clip').kind, PlayerSourceKind.progressive);
      expect(
        PlayerSource(hls.request, mimeType: 'application/x-mpegURL').kind,
        PlayerSourceKind.hls,
      );
    });
  });

  group('the platform session', () {
    setUp(() => backend = backendOver(SimulatedHost()));
    tearDown(() => backend.dispose());

    PictureInPictureContract.run(() => backend.pictureInPicture);

    test('an engine names the output of its platform player', () async {
      final engine = backend.create(clip)..prepare();
      expect(engine.soundOutput, isNull);
      for (var i = 0; i < 10; i++) {
        await settle();
      }
      expect(engine.state.value.phase, PlayerPhase.ready);
      expect(engine.soundOutput, host.live.single.soundOutput);
    });

    test('a pause the platform made by itself is not the wish of the '
        'host', () async {
      final engine = backend.create(clip)
        ..prepare()
        ..play();
      for (var i = 0; i < 10; i++) {
        await settle();
      }
      expect(engine.state.value.phase, PlayerPhase.ready);
      host.live.single.pauseAhead();
      await settle();
      expect(engine.state.value.playing, isTrue);
      final at = engine.position;
      await settle();
      expect(engine.position, at);
      engine.play();
      await settle();
      expect(host.live.single.isPausedAhead, isFalse);
    });

    test('its arbiter is one, for videos alone', () async {
      expect(backend.arbiter, same(backend.arbiter));
      expect(backend.arbiter, isA<PolicySoundArbiter>());
    });

    test('picture in picture follows the platform', () async {
      await settle();
      final engine = backend.create(clip)..prepare();
      for (var i = 0; i < 10; i++) {
        await settle();
      }
      expect(backend.pictureInPicture.isSupported, isTrue);

      backend.pictureInPicture.start(engine);
      await settle();
      expect(backend.pictureInPicture.active.value, engine);

      backend.pictureInPicture.stop();
      await settle();
      expect(backend.pictureInPicture.active.value, isNull);
    });

    test('closing the window pauses its player; returning does not', () async {
      await settle();
      final engine = backend.create(clip)..prepare();
      for (var i = 0; i < 10; i++) {
        await settle();
      }
      engine.play();
      final pip = backend.pictureInPicture;

      pip
        ..start(engine)
        ..stop();
      await settle();
      expect(engine.state.value.playing, isTrue);

      pip.start(engine);
      await settle();
      host.dismissPictureInPicture(host.live.single.id);
      await settle();
      expect(pip.active.value, isNull);
      expect(engine.state.value.playing, isFalse);
    });

    test('the probe becomes the device', () async {
      final device = await backend.device;

      expect(device.isHighClass, isTrue);
      expect(device.instanceCountsKnown, isFalse);
    });

    test('going to the background pauses players', () async {
      final engine = backend.create(clip)..prepare();
      for (var i = 0; i < 10; i++) {
        await settle();
      }
      engine.play();
      await settle();

      final binding = TestWidgetsFlutterBinding.instance;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      addTearDown(
        () => binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.resumed),
      );
      await settle();

      expect(engine.state.value.playing, isFalse);
      expect(host.live.single.playing, isFalse);
    });

    test('in the background a player goes by its own use', () async {
      Future<PlayerEngine> playing(PlayerEngineUse use) async {
        final engine = backend.create(clip, use: use)..prepare();
        for (var i = 0; i < 10; i++) {
          await settle();
        }
        return engine..play();
      }

      final video = await playing(const PlayerEngineUse());
      final song = await playing(PlayerEngineUse.sound);
      await settle();
      expect(
        [for (final player in host.live) player.settings.playsInBackground],
        [false, true],
      );

      final binding = TestWidgetsFlutterBinding.instance;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      addTearDown(
        () => binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.resumed),
      );
      await settle();

      expect(video.state.value.playing, isFalse);
      expect(song.state.value.playing, isTrue);
    });

    test('a pitch of its own above normal speed crosses with it', () async {
      for (final use in const [
        PlayerEngineUse(pitchWhenFaster: 0.95),
        PlayerEngineUse(),
      ]) {
        backend.create(clip, use: use).prepare();
        for (var i = 0; i < 10; i++) {
          await settle();
        }
      }
      expect(
        [for (final player in host.live) player.settings.pitchWhenFaster],
        [0.95, null],
      );
    });

    test('with background audio, players keep playing', () async {
      backend.dispose();
      backend = backendOver(SimulatedHost(), backgroundAudio: true);
      final engine = backend.create(clip)..prepare();
      for (var i = 0; i < 10; i++) {
        await settle();
      }
      engine.play();
      await settle();

      final binding = TestWidgetsFlutterBinding.instance;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      addTearDown(
        () => binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.resumed),
      );
      await settle();

      expect(engine.state.value.playing, isTrue);
      expect(host.live.single.settings.playsInBackground, isTrue);
    });
  });
}

/// A stopwatch the test moves by hand.
final class _ManualClock implements Stopwatch {
  Duration _elapsed = Duration.zero;

  void advance(Duration by) => _elapsed += by;

  @override
  Duration get elapsed => _elapsed;

  @override
  int get elapsedMicroseconds => _elapsed.inMicroseconds;

  @override
  int get elapsedMilliseconds => _elapsed.inMilliseconds;

  @override
  int get elapsedTicks => _elapsed.inMicroseconds;

  @override
  int get frequency => 1000000;

  @override
  bool get isRunning => true;

  @override
  void reset() => _elapsed = Duration.zero;

  @override
  void start() {}

  @override
  void stop() {}
}

/// A timer that never fires: the test runs the watchdog's check itself.
final class _NoTimer implements Timer {
  @override
  void cancel() {}

  @override
  bool get isActive => true;

  @override
  int get tick => 0;
}
