import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/backend/player_backend.dart';
import 'package:mpx_player/src/player/player_state.dart';

/// What a [PlayerEngine] contract run needs besides the backend: media that
/// plays, media that does not, and a way to let the engine react.
final class PlayerEngineHarness {
  /// Creates a harness.
  ///
  /// [playable] must be at least [minimumDuration] long; [settle] lets the
  /// engine's work run once (a microtask turn for a fake, a short wait for a
  /// native engine).
  const PlayerEngineHarness({
    required this.backend,
    required this.playable,
    required this.unplayable,
    required this.settle,
    this.use = const PlayerEngineUse(),
    this.refusePlay,
    this.sounds,
    this.attempts = 200,
  });

  /// The backend under test.
  final PlayerBackend backend;

  /// Media that plays.
  final MediaKey playable;

  /// Media that cannot play.
  final MediaKey unplayable;

  /// What the engines are made for. The picture part makes its own for a
  /// picture.
  final PlayerEngineUse use;

  /// Makes the platform refuse the next play, or null where none ever does.
  final void Function()? refusePlay;

  /// Has an engine that plays sound for a moment; null where [settle] does.
  final void Function(PlayerEngine engine)? sounds;

  /// Lets the engine's pending work run.
  final Future<void> Function() settle;

  /// How many [settle]s a test waits for a state before it fails.
  final int attempts;

  /// The shortest [playable] media the suite works with.
  static const Duration minimumDuration = Duration(seconds: 10);
}

/// The contract a [PlayerEngine] meets; see its documentation. Every engine
/// passes the [core]; one that shows a picture passes the [picture] part too.
abstract final class PlayerEngineContract {
  /// Runs both parts, each as a test group. [create] builds a fresh harness
  /// for each test.
  static void run(PlayerEngineHarness Function() create) {
    core(create);
    picture(create);
  }

  /// Runs what holds for a [SoundTapEngine], which [create]'s backend makes.
  static void tap(PlayerEngineHarness Function() create) {
    group('SoundTapEngine contract', () {
      final rig = _Rig(create);
      late List<Float32List> heard;

      setUp(() => heard = []);

      PlayerSoundTap tap() => PlayerSoundTap(
        every: const Duration(milliseconds: 10),
        samples: 256,
        onSound: heard.add,
      );

      Future<void> sounds(PlayerEngine engine) async {
        for (var i = 0; i < 20; i++) {
          rig.harness.sounds?.call(engine);
          await rig.harness.settle();
        }
      }

      Future<SoundTapEngine> prepared({bool tapsSound = true}) async =>
          await rig.prepared(
                use: PlayerEngineUse(hasPicture: false, tapsSound: tapsSound),
              )
              as SoundTapEngine;

      test('hears what plays, and nothing once it is paused', () async {
        final engine = await prepared()
          ..tapSound(tap());
        await sounds(engine);
        expect(heard, isEmpty);
        engine.play();
        await sounds(engine);
        expect(heard, isNotEmpty);
        expect(heard.last.length, inInclusiveRange(1, 256));
        engine.pause();
        await rig.harness.settle();
        heard.clear();
        await sounds(engine);
        expect(heard, isEmpty);
      });

      test('may be tapped before it is ready', () async {
        final engine =
            rig.engineFor(
                    rig.harness.playable,
                    use: const PlayerEngineUse(
                      hasPicture: false,
                      tapsSound: true,
                    ),
                  )
                  as SoundTapEngine
              ..tapSound(tap())
              ..prepare()
              ..play();
        await rig.until(engine, (state) => state.phase == PlayerPhase.ready);
        await sounds(engine);
        expect(heard, isNotEmpty);
      });

      test('hears nothing once it is not tapped, or disposed', () async {
        final engine = await prepared()
          ..tapSound(tap())
          ..play();
        await sounds(engine);
        engine.tapSound(null);
        await rig.harness.settle();
        heard.clear();
        await sounds(engine);
        expect(heard, isEmpty);
        engine
          ..tapSound(tap())
          ..dispose();
        await rig.harness.settle();
        heard.clear();
        await rig.harness.settle();
        expect(heard, isEmpty);
      });

      test('hears nothing when it was not made for it', () async {
        final engine = await prepared(tapsSound: false)
          ..tapSound(tap())
          ..play();
        await sounds(engine);
        expect(heard, isEmpty);
      });
    });
  }

  /// Runs what holds for every engine, with a picture and without.
  static void core(PlayerEngineHarness Function() create) {
    group('PlayerEngine contract', () {
      final rig = _Rig(create);

      test('starts idle', () {
        final engine = rig.engineFor(rig.harness.playable);

        expect(engine.state.value.phase, PlayerPhase.idle);
        expect(engine.position, Duration.zero);
      });

      test('prepares to ready with a duration', () async {
        final engine = await rig.prepared();
        final state = engine.state.value;

        expect(
          state.duration,
          greaterThanOrEqualTo(PlayerEngineHarness.minimumDuration),
        );
        expect(state.playing, isFalse);
      });

      test('made for sound alone it has no texture and no size', () async {
        final engine = await rig.prepared(
          use: const PlayerEngineUse(hasPicture: false),
        );
        engine.play();
        await rig.until(engine, (state) => state.playing);
        await rig.harness.settle();

        final state = engine.state.value;
        expect(state.textureId, isNull);
        expect(state.videoSize, isNull);
        expect(state.firstFrameRendered, isFalse);
        expect(state.phase, isNot(PlayerPhase.failed));
      });

      test('its sound has an output of its own once it is ready', () async {
        final engine = await rig.prepared();
        final other = await rig.prepared();
        expect(engine.soundOutput, isNotNull);
        expect(other.soundOutput, isNotNull);
        expect(other.soundOutput, isNot(engine.soundOutput));
      });

      test('passes through preparing', () {
        final engine = rig.engineFor(rig.harness.playable)..prepare();

        expect(engine.state.value.phase, PlayerPhase.preparing);
      });

      test('starts where it is asked to', () async {
        final engine = await rig.prepared(startAt: const Duration(seconds: 3));

        expect(engine.position, const Duration(seconds: 3));
      });

      test('play and pause set and clear the wish to play', () async {
        final engine = await rig.prepared();

        engine.play();
        await rig.until(engine, (state) => state.playing);
        engine.pause();
        await rig.until(engine, (state) => !state.playing);
      });

      test('seeks, clamped to the media', () async {
        final engine = await rig.prepared();

        engine.seekTo(const Duration(seconds: 4));
        await rig.harness.settle();
        expect(engine.position, const Duration(seconds: 4));

        engine.seekTo(const Duration(days: 1));
        await rig.harness.settle();
        expect(engine.position, engine.state.value.duration);
      });

      test('of quick seeks the last counts, and none comes after it', () async {
        final engine = await rig.prepared();
        for (var tenth = 1; tenth <= 40; tenth++) {
          engine.seekTo(Duration(milliseconds: tenth * 100));
        }
        for (var i = 0; i < 5; i++) {
          await rig.harness.settle();
          expect(engine.position, const Duration(seconds: 4));
        }

        engine
          ..seekTo(const Duration(seconds: 1))
          ..seekTo(const Duration(seconds: 2))
          ..play();
        await rig.until(engine, (state) => state.playing);
        expect(
          engine.position,
          greaterThanOrEqualTo(const Duration(seconds: 2)),
        );
      });

      test('a seek while preparing applies once ready', () async {
        final engine = rig.engineFor(rig.harness.playable)
          ..prepare()
          ..seekTo(const Duration(seconds: 2));
        await rig.until(engine, (state) => state.phase == PlayerPhase.ready);

        expect(engine.position, const Duration(seconds: 2));
      });

      test('reports speed, looping and volume', () async {
        final engine = await rig.prepared();

        engine
          ..setSpeed(1.5)
          ..setLooping(looping: true)
          ..setVolume(0.25);
        await rig.until(
          engine,
          (state) =>
              state.speed == 1.5 && state.looping && state.volume == 0.25,
        );
      });

      test('a volume reached over a time is told at once', () async {
        final engine = await rig.prepared();
        engine
          ..play()
          ..setVolume(0.05, over: const Duration(milliseconds: 100));

        expect(engine.state.value.volume, 0.05);
        engine.setVolume(1);
        expect(engine.state.value.volume, 1);
      });

      test('goes above 1 only for a use that asks for it', () async {
        final engine = await rig.prepared();
        engine.setVolume(2);
        expect(engine.state.value.volume, 1);
      });

      test('plays on whatever output it is sent to', () async {
        final engine = rig.engineFor(rig.harness.playable)
          ..setOutput(const SoundOutput.device('gone'))
          ..prepare();
        await rig.until(engine, (state) => state.phase == PlayerPhase.ready);
        engine
          ..play()
          ..setOutput(const SoundOutput.system())
          ..setOutput(const SoundOutput.device('gone'));
        await rig.until(engine, (state) => state.playing);
        await rig.harness.settle();

        expect(engine.state.value.phase, isNot(PlayerPhase.failed));
      });

      test('a play the platform refuses is told, and the next one is a new '
          'try', () async {
        final refusePlay = rig.harness.refusePlay;
        if (refusePlay == null) return;
        final engine = await rig.prepared();
        refusePlay();
        engine.play();
        await rig.until(engine, (state) => state.isRefused);
        expect(engine.state.value.playing, isFalse);
        expect(engine.state.value.phase, PlayerPhase.ready);

        engine.play();
        await rig.until(engine, (state) => state.playing);
        expect(engine.state.value.isRefused, isFalse);
      });

      test('media that cannot play fails with an error', () async {
        final engine = rig.engineFor(rig.harness.unplayable)..prepare();
        await rig.until(engine, (state) => state.phase == PlayerPhase.failed);

        expect(engine.state.value.error, isNotNull);
      });

      test('is silent after dispose, and dispose is idempotent', () async {
        final engine = await rig.prepared();
        var heard = 0;
        engine.state.addListener(() => heard++);

        engine
          ..dispose()
          ..dispose()
          ..play()
          ..seekTo(const Duration(seconds: 1));
        await rig.harness.settle();

        expect(heard, 0);
      });
    });
  }

  /// Runs what holds for an engine with a picture.
  static void picture(PlayerEngineHarness Function() create) {
    group('PlayerEngine picture contract', () {
      final rig = _Rig(create, use: const PlayerEngineUse());

      test('holds no texture before it is prepared', () {
        final engine = rig.engineFor(rig.harness.playable);

        expect(engine.state.value.textureId, isNull);
      });

      test('has a texture and a size once it is ready', () async {
        final engine = await rig.prepared();
        final state = engine.state.value;

        expect(state.textureId, isNotNull);
        expect(state.videoSize, isNotNull);
      });

      test('has no texture once it failed', () async {
        final engine = rig.engineFor(rig.harness.unplayable)..prepare();
        await rig.until(engine, (state) => state.phase == PlayerPhase.failed);

        expect(engine.state.value.textureId, isNull);
      });

      test(
        'takes colour changes at any time, with a chain and without',
        () async {
          final adjust = AdjustPart(values: const {AdjustTool.exposure: 0.5});
          for (final withEffects in [false, true]) {
            final engine = rig.harness.backend.create(
              rig.harness.playable,
              withEffects: withEffects,
            );
            rig.engines.add(engine);
            engine
              ..setAdjust(adjust)
              ..prepare();
            await rig.until(
              engine,
              (state) => state.phase == PlayerPhase.ready,
            );
            engine
              ..play()
              ..setAdjust(null)
              ..setAdjust(adjust)
              ..seekTo(const Duration(seconds: 2));
            await rig.until(engine, (state) => state.firstFrameRendered);
            expect(engine.state.value.phase, isNot(PlayerPhase.failed));
            engine
              ..dispose()
              ..setAdjust(null);
          }
        },
      );
    });
  }
}

/// A harness per test and the engines made of it.
final class _Rig {
  _Rig(PlayerEngineHarness Function() create, {PlayerEngineUse? use})
    : _use = use {
    setUp(() => harness = create());
    tearDown(() {
      for (final engine in engines) {
        engine.dispose();
      }
      engines.clear();
    });
  }

  final PlayerEngineUse? _use;
  late PlayerEngineHarness harness;
  final List<PlayerEngine> engines = [];

  PlayerEngine engineFor(MediaKey key, {PlayerEngineUse? use}) {
    final engine = harness.backend.create(key, use: use ?? _use ?? harness.use);
    engines.add(engine);
    return engine;
  }

  Future<void> until(
    PlayerEngine engine,
    bool Function(PlayerState state) done,
  ) async {
    for (var i = 0; i < harness.attempts; i++) {
      if (done(engine.state.value)) return;
      await harness.settle();
    }
    fail('Engine never reached the state; last: ${engine.state.value}');
  }

  Future<PlayerEngine> prepared({
    Duration startAt = Duration.zero,
    PlayerEngineUse? use,
  }) async {
    final engine = engineFor(harness.playable, use: use)
      ..prepare(startAt: startAt);
    await until(engine, (state) => state.phase == PlayerPhase.ready);
    return engine;
  }
}
