import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/src/pcm/pcm_player.dart';

import 'extra_output_device.dart';
import 'pcm_path.dart';

/// The PCM path measured over the real output, muted, and the pass by ear.
///
/// The limits hold it to the exit condition: no underrun, a position that
/// keeps to the output's clock, starts and pauses nobody waits for.
abstract final class PcmPathSuite {
  static const bool _isByEar = bool.fromEnvironment('PCM_BY_EAR');
  static const bool _isMuted = bool.fromEnvironment('PCM_MUTED');
  static const String _folder = String.fromEnvironment('PCM_RENDER');
  static const String _voice = String.fromEnvironment('PCM_VOICE');
  static const int _seconds = int.fromEnvironment(
    'PCM_SECONDS',
    defaultValue: 60,
  );

  /// The file named with `--dart-define=PCM_VOICE=<path>`, or the bundled one.
  static Future<Uint8List> _file() async => _voice.isEmpty
      ? await PcmPathMeasurement.bundled()
      : await File(_voice).readAsBytes();

  /// A muted player of that file.
  static Future<PcmPlayer> open() => openOn(null);

  /// A muted player of that file, in [device].
  static Future<PcmPlayer> openOn(String? device) async => PcmPlayer.open(
    PcmPathMeasurement.codec.openNative(await _file()),
    output: PcmOutput(device: device, isMuted: true),
  );

  /// Declares the tests.
  static void run() {
    group('the PCM path, muted', skip: _isByEar, () {
      late PcmPathMeasurement measurement;
      setUpAll(() async {
        measurement = await PcmPathMeasurement.of(await _file());
      });

      test('latencies', timeout: const Timeout(Duration(minutes: 3)), () async {
        final figures = await measurement.latencies();
        debugPrint('PCM ${Platform.operatingSystemVersion}');
        '${SoundReport(figures: figures)}'.split('\n').forEach(debugPrint);
        final [cold, rested, running, paused, sought, _, _] = figures;
        expect(cold.median, lessThan(const Duration(milliseconds: 500)));
        expect(rested.median, lessThan(const Duration(milliseconds: 500)));
        expect(running.median, lessThan(const Duration(milliseconds: 100)));
        expect(paused.median, lessThan(const Duration(milliseconds: 100)));
        expect(sought.median, lessThan(const Duration(milliseconds: 100)));
      });

      test(
        'a minute at each speed',
        timeout: const Timeout(Duration(minutes: 10)),
        () async {
          final runs = [
            for (final speed in PcmPathMeasurement.speeds)
              await measurement.run(speed, const Duration(seconds: _seconds)),
          ];
          debugPrint('PCM $_seconds s at each speed');
          [PcmRun.header, ...runs].join('\n').split('\n').forEach(debugPrint);
          for (final run in runs) {
            expect(run.underruns, 0, reason: 'at ${run.speed}');
            expect(
              run.drift.abs(),
              lessThan(const Duration(milliseconds: 5)),
              reason: 'at ${run.speed}',
            );
          }
        },
      );

      test(
        'no underrun under load',
        timeout: const Timeout(Duration(minutes: 2)),
        () async {
          final underruns = await measurement.underLoad(
            const Duration(seconds: 20),
          );
          debugPrint('PCM underruns in 20 s of load at 2.5: $underruns');
          expect(underruns, 0);
        },
      );

      test('a lost device: it goes on in the default one', () async {
        final figures = <Duration>[];
        for (var i = 0; i < 5; i++) {
          if (Platform.isMacOS) {
            final device = ExtraOutputDevice.add();
            // The system tells of a new device a little later.
            await Future<void>.delayed(const Duration(milliseconds: 500));
            figures.add(
              await measurement.loss(
                ExtraOutputDevice.uid,
                (_) => device.remove(),
              ),
            );
          } else {
            figures.add(
              await measurement.loss(null, (player) => player.loseOutput()),
            );
          }
        }
        final figure = SoundFigure('a lost device: silence', figures);
        '${SoundReport(figures: [figure])}'.split('\n').forEach(debugPrint);
        expect(figure.worst, lessThan(const Duration(seconds: 1)));
      });

      test(
        'a device is known by the id of the device layer too',
        skip: !Platform.isMacOS,
        () async {
          final device = ExtraOutputDevice.add();
          await Future<void>.delayed(const Duration(milliseconds: 500));
          final player = PcmPlayer.open(
            PcmPathMeasurement.codec.openNative(await _file()),
            output: PcmOutput(device: ExtraOutputDevice.layerId, isMuted: true),
          )..play();
          await Future<void>.delayed(const Duration(milliseconds: 500));
          final events = <PcmPlayerEvent>[];
          player.events.listen(events.add);
          device.remove();
          await Future<void>.delayed(const Duration(milliseconds: 500));
          // Only one that played there hears of it.
          expect(events, [PcmPlayerEvent.outputLost]);
          await player.dispose();
        },
      );

      test(
        'a device goes while its player closes',
        skip: !Platform.isMacOS,
        timeout: const Timeout(Duration(minutes: 1)),
        () async {
          for (var i = 0; i < 60; i++) {
            final device = ExtraOutputDevice.add();
            await Future<void>.delayed(const Duration(milliseconds: 50));
            final player = await openOn(ExtraOutputDevice.uid);
            player.play();
            await Future<void>.delayed(const Duration(milliseconds: 50));
            device.remove();
            await Future<void>.delayed(Duration(milliseconds: i % 30));
            player.setDevice(null);
            await player.dispose();
          }
        },
      );

      test(
        'the device layer plays it too',
        skip: _isByEar || !Platform.isMacOS,
        timeout: const Timeout(Duration(minutes: 2)),
        () async {
          final layer = SoundDeviceLayer.open();
          expect(layer, isNotNull);
          final figure = await measurement.throughLayer(layer!);
          '${SoundReport(figures: [figure])}'.split('\n').forEach(debugPrint);
          await layer.dispose();
        },
      );
    });

    test(
      'by ear',
      skip: !_isByEar,
      timeout: const Timeout(Duration(minutes: 60)),
      () async {
        for (final speed in PcmPathMeasurement.speeds) {
          debugPrint('PCM now at $speed');
          final player = PcmPlayer.open(
            PcmPathMeasurement.codec.openNative(await _file()),
            output: const PcmOutput(isMuted: _isMuted),
          )..setSpeed(speed);
          final over = player.events.firstWhere(
            (event) => event != PcmPlayerEvent.outputLost,
          );
          player.play();
          expect(await over, PcmPlayerEvent.ended);
          await player.dispose();
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      },
    );

    test(
      'written to files',
      timeout: const Timeout(Duration(minutes: 30)),
      skip: _folder.isEmpty,
      () async {
        final file = await _file();
        for (final speed in PcmPathMeasurement.speeds) {
          final path = '$_folder/$speed.wav';
          await File(
            path,
          ).writeAsBytes(await PcmPathMeasurement.rendered(file, speed));
          debugPrint('PCM $path');
        }
      },
    );
  }
}
