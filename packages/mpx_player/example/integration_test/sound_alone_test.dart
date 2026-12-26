import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';
import 'package:mpx_player_example/local_media.dart';

import 'muted_backend.dart';

/// Sound files on the platform's own player, with no picture and nothing to
/// draw into: a voice, an MP3 and an M4A through the bytes cache. Nothing is
/// heard: they play too low. The screen says what runs. With
/// `--dart-define=BY_EAR=true` each file is played aloud at a few speeds, for a
/// person to listen to.
///
/// Android's player opens all three; Apple's opens no Ogg.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final files = {
    if (Platform.isAndroid) 'an Ogg/Opus voice': LocalMedia.voice,
    'an MP3': LocalMedia.chord,
    'an M4A': LocalMedia.chordM4a,
  };

  late LocalMedia media;
  late PlayerBackend backend;

  setUpAll(() async {
    media = await LocalMedia.start();
    backend = MutedBackend(media.backend);
    runApp(
      const ColoredBox(
        color: Color(0xFFFFFFFF),
        child: Center(
          child: Text(
            'Playing sound files, muted',
            textDirection: TextDirection.ltr,
            style: TextStyle(color: Color(0xFF000000), fontSize: 20),
          ),
        ),
      ),
    );
  });
  tearDownAll(() => media.close());

  Future<void> until(PlayerEngine engine, bool Function() done) async {
    for (var i = 0; i < 1000; i++) {
      if (done()) return;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    fail('never happened: ${engine.state.value} at ${engine.position}');
  }

  PlayerEngine make(MediaKey key) {
    final engine = backend.create(key, use: PlayerEngineUse.sound);
    addTearDown(engine.dispose);
    return engine;
  }

  Future<PlayerEngine> ready(MediaKey key) async {
    final engine = make(key)..prepare();
    await until(engine, () => engine.state.value.phase == PlayerPhase.ready);
    return engine;
  }

  for (final MapEntry(key: name, value: key) in files.entries) {
    group(name, () {
      PlayerEngineContract.core(
        () => PlayerEngineHarness(
          backend: backend,
          playable: key,
          unplayable: LocalMedia.garbage,
          use: PlayerEngineUse.sound,
          settle: () => Future<void>.delayed(const Duration(milliseconds: 50)),
        ),
      );

      test('plays to its end with no surface', () async {
        final engine = await ready(key);
        final watch = Stopwatch()..start();
        engine.play();
        await until(
          engine,
          () => engine.state.value.phase == PlayerPhase.ended,
        );

        final duration = engine.state.value.duration!;
        expect(engine.position, duration);
        expect(engine.state.value.textureId, isNull);
        expect(watch.elapsedMilliseconds, closeTo(12000, 500));
        expect(duration.inMilliseconds, closeTo(12000, 60));
      });

      test('goes at the speed it is given', () async {
        final engine = await ready(key);
        engine
          ..setSpeed(2)
          ..play();
        await until(engine, () => engine.position.inMilliseconds > 2000);
        final from = engine.position;
        final watch = Stopwatch()..start();
        await until(engine, () => engine.position.inMilliseconds > 8000);

        final moved = (engine.position - from).inMilliseconds;
        expect(moved / watch.elapsedMilliseconds, closeTo(2, 0.1));
      });
    });
  }

  for (final MapEntry(key: name, value: key) in files.entries) {
    test(
      '$name, by ear',
      skip: !const bool.fromEnvironment('BY_EAR'),
      () async {
        final engine = media.backend.create(key, use: PlayerEngineUse.sound)
          ..prepare()
          ..play();
        addTearDown(engine.dispose);
        for (final speed in [1.0, 1.2, 1.5, 2.0]) {
          engine
            ..setSpeed(speed)
            ..seekTo(Duration.zero);
          await Future<void>.delayed(const Duration(seconds: 4));
        }
      },
    );
  }

  group('the time to the sound', skip: !Platform.isAndroid, () {
    for (final MapEntry(key: name, value: key) in files.entries) {
      test('of $name', timeout: const Timeout(Duration(minutes: 3)), () async {
        final opened = <int>[];
        final played = <int>[];
        final sought = <int>[];
        for (var i = 0; i < 15; i++) {
          final engine = make(key);
          opened.add(
            await _FirstSound.after(
              () => engine
                ..prepare()
                ..play(),
            ),
          );
          sought.add(
            await _FirstSound.after(
              () => engine.seekTo(const Duration(seconds: 7)),
            ),
          );
          engine.pause();
          await Future<void>.delayed(const Duration(milliseconds: 200));
          played.add(await _FirstSound.after(engine.play));
          engine.dispose();
        }
        debugPrint(
          '$name: open and play ${_of(opened)}, play ${_of(played)}, '
          'seek while playing ${_of(sought)}',
        );
        for (final times in [opened, played, sought]) {
          expect(times.reduce((a, b) => a > b ? a : b), lessThan(1000));
        }
      });
    }
  });
}

String _of(List<int> times) {
  final sorted = [...times]..sort();
  return '${sorted[sorted.length ~/ 2]} ms '
      '(p95 ${sorted[(sorted.length * 0.95).ceil() - 1]}, '
      'worst ${sorted.last})';
}

/// When a sound leaves the device, as the player's line in the log says it.
abstract final class _FirstSound {
  static final RegExp _line = RegExp(r'player \d+ sounds from (\d+)');

  /// The milliseconds from [act] to the first sound after it.
  static Future<int> after(void Function() act) async {
    final known = (await _all()).length;
    final from = DateTime.now().millisecondsSinceEpoch;
    act();
    for (var i = 0; i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final all = await _all();
      if (all.length > known) return all[known] - from;
    }
    fail('no sound was told of');
  }

  // An app reads its own lines only.
  static Future<List<int>> _all() async {
    final log = await Process.run('logcat', ['-d', '-s', 'mpx_player']);
    return [
      for (final match in _line.allMatches(log.stdout as String))
        int.parse(match.group(1)!),
    ];
  }
}
