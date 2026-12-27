import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/mpx_opus.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player_example/local_media.dart';

/// The phone at the ear, by hand and muted: what the sensors tell, when they
/// are read, the level of a voice, and what a raise starts. Each step is a line
/// on the screen and in the log.
///
///     flutter run -t integration_test/ear_by_hand.dart
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final lines = ValueNotifier<List<String>>(const []);
  runApp(
    MaterialApp(
      home: Scaffold(
        body: SafeArea(
          child: ValueListenableBuilder(
            valueListenable: lines,
            builder: (context, lines, _) =>
                ListView(children: [for (final line in lines) Text(line)]),
          ),
        ),
      ),
    ),
  );
  void say(String line) {
    debugPrint('EAR $line');
    lines.value = [...lines.value, line];
  }

  unawaited(_run(say));
}

Future<void> _wait(int seconds) => Future.delayed(Duration(seconds: seconds));

Future<void> _run(void Function(String line) say) async {
  final isPhone = Platform.isAndroid || Platform.isIOS;
  final platform = Platform.isAndroid
      ? SoundPlatform.android
      : Platform.isIOS
      ? SoundPlatform.ios
      : SoundPlatform.desktop;

  // The sensors alone, all of them.
  final sensors = PlatformEarSensors();
  say('abilities: ${await sensors.abilities}');
  final read = <String, int>{};
  final samples = sensors.samples.listen((sample) {
    final name = switch (sample) {
      EarSample$Distance(:final distance, :final maximum) =>
        'distance $distance of $maximum',
      EarSample$Gravity() => 'gravity',
      EarSample$Movement() => 'movement',
      EarSample$Acceleration() => 'acceleration',
    };
    read[name] = (read[name] ?? 0) + 1;
  });
  sensors.sense(
    const EarSense(
      near: true,
      motionEvery: Duration(milliseconds: 30),
      turnsScreenOff: true,
    ),
  );
  say('SENSING for 6 s');
  await _wait(6);
  say('read $read');
  sensors.sense(EarSense.nothing);
  read.clear();
  say('NOT SENSING for 4 s');
  await _wait(4);
  say('read $read');
  await samples.cancel();
  await sensors.dispose();

  // The arbiter over them, with a player.
  final media = await LocalMedia.start();
  final sounds = SoundPolicies.of(platform);
  final ear = isPhone ? PlatformEarSensors.detector() : null;
  final arbiter = PolicySoundArbiter(
    policy: sounds,
    hands: PlatformSoundHands.forPlatform()!,
    ear: ear,
    readInputs: () => const SoundInputs(
      switches: {
        SoundSwitch.raiseToListen: true,
        SoundSwitch.raiseToRecord: true,
      },
    ),
  );
  await _wait(1);
  if (arbiter.otherAppPlays) {
    say('another app plays: nothing more');
    await arbiter.dispose();
    return;
  }
  final player = PolicySharedPlayer(
    backends: PlayerBackends(
      table: PlayerEngineTable.of(defaultTargetPlatform),
      backends: {
        PlayerEngineKind.system: media.backend,
        if (!Platform.isAndroid)
          PlayerEngineKind.pcm: media.openPcm(
            files: LibopusCodec(),
            arbiter: arbiter,
          ),
      },
    ),
    arbiter: arbiter,
    policy: SharedPlayerPolicy.of(platform).copyWith(
      // Without the floor, under which a quiet voice counts as silence.
      level: () => const PlaybackSpectrumRule(floor: 0, byFinePart: false),
    ),
    routes: sounds.routes,
  )..setMuted(muted: true);
  ear?.addEarListener(() => say('at the ear: ${ear.isAtEar}'));
  final voice = PlaybackItem(
    key: const PlaybackItemKey('hand', 'voice'),
    kind: SoundKind.voiceMessage,
    media: LocalMedia.voice,
    mimeType: LocalMedia.mimeTypeOf(LocalMedia.voice),
  );
  ear?.enter(
    RaiseSurface(
      mayStart: () => true,
      onRaised: (after) {
        say('raised, records after $after');
        player.play(voice);
      },
      onLowered: () => say('lowered'),
    ),
  );
  final levels = <PlaybackLevel>[];
  void hear() {
    if (player.voice.level.value case final level?) levels.add(level);
  }

  player.voice.level.addListener(hear);
  player.play(voice);
  say('PLAYING the voice for 5 s, muted');
  await _wait(5);
  say('${player.voice.state.value.runtimeType} at ${player.voice.position}');
  final loudest = levels.fold<double>(
    0,
    (a, b) => a > b.loudness ? a : b.loudness,
  );
  say(
    '${levels.length} levels, '
    '${levels.toSet().length} different, the loudest $loudest',
  );
  player.voice.level.removeListener(hear);
  levels.clear();
  await _wait(2);
  say('not listened to: ${levels.length} levels');
  player.voice.close();
  say('AT REST: raise the phone');
}
