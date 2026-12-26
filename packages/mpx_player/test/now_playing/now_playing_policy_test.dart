import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

void main() {
  const voice = SoundKind.voiceMessage;
  const round = SoundKind.roundMessage;
  const music = SoundKind.music;
  const all = {voice, round, music};
  const none = <SoundKind>{};
  final presets = [
    for (final platform in const [
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    ])
      NowPlayingPolicy.of(platform, isWeb: false),
    NowPlayingPolicy.of(TargetPlatform.android, isWeb: true),
  ];
  Object? Function(NowPlayingPolicy) offers(
    SoundKind kind,
    NowPlayingControl control,
  ) =>
      (policy) => policy.controls[kind]?.contains(control) ?? false;

  // One line per value of the publisher's table: Android, iOS, macOS, Windows,
  // Linux, web.
  final values = <String, (Object? Function(NowPlayingPolicy), List<Object?>)>{
    'V-34 kinds shown': (
      (policy) => policy.controls.keys.toSet(),
      [
        all,
        {music},
        all,
        all,
        all,
        all,
      ],
    ),
    for (final (control, ofMusic, ofVoice) in const [
      (
        NowPlayingControl.playPause,
        [true, true, true, true, true, true],
        [true, false, true, true, true, true],
      ),
      (
        NowPlayingControl.next,
        [true, true, true, true, true, true],
        [false, false, true, true, true, true],
      ),
      (
        NowPlayingControl.previous,
        [true, true, true, true, true, true],
        [false, false, true, true, true, true],
      ),
      (
        NowPlayingControl.stop,
        [true, false, true, true, true, true],
        [true, false, true, true, true, true],
      ),
      (
        NowPlayingControl.seek,
        [true, true, true, true, true, true],
        [true, false, true, true, true, true],
      ),
      (
        NowPlayingControl.skip,
        [false, false, true, false, true, true],
        [false, false, true, false, true, true],
      ),
      (
        NowPlayingControl.repeat,
        [true, false, false, false, true, false],
        [false, false, false, false, false, false],
      ),
      (
        NowPlayingControl.shuffle,
        [true, false, false, false, true, false],
        [false, false, false, false, false, false],
      ),
      (
        NowPlayingControl.speed,
        [false, false, false, false, false, false],
        [false, false, false, false, false, false],
      ),
      (
        NowPlayingControl.volume,
        [false, false, false, false, true, false],
        [false, false, false, false, true, false],
      ),
      (
        NowPlayingControl.open,
        [true, false, false, true, true, false],
        [true, false, false, true, true, false],
      ),
    ]) ...{
      'V-34 music offers ${control.name}': (offers(music, control), ofMusic),
      'V-34 P-14 a voice offers ${control.name}': (
        offers(voice, control),
        ofVoice,
      ),
      'V-34 P-14 a round offers ${control.name}': (
        offers(round, control),
        ofVoice,
      ),
    },
    'V-34 steps need a neighbour': (
      (policy) => policy.stepsNeedNeighbour,
      [false, false, true, true, true, false],
    ),
    'M-37 hidden while locked': (
      (policy) => policy.hidesWhenLocked,
      [false, false, true, true, true, false],
    ),
    'V-35 keeps the app awake': (
      (policy) => policy.keepsAppAwake,
      [all, none, all, all, all, none],
    ),
    'V-35 keeps the screen on': (
      (policy) => policy.keepsScreenOn,
      [
        {round},
        none,
        {round},
        {round},
        {round},
        none,
      ],
    ),
  };
  values.forEach((name, value) {
    final (read, expected) = value;
    test(name, () => expect([...presets.map(read)], expected));
  });

  test('V-34 a skip goes 15 s on macOS and 10 s in a browser', () {
    expect(NowPlayingPolicy.$MacOS.skipBy, const Duration(seconds: 15));
    expect(NowPlayingPolicy.$Web.skipBy, const Duration(seconds: 10));
  });

  test('a host takes the seek of Windows away', () {
    const preset = NowPlayingPolicy.$Windows;
    final own = preset.copyWith(
      controls: preset.controls.map(
        (kind, controls) =>
            MapEntry(kind, controls.difference({NowPlayingControl.seek})),
      ),
    );
    for (final kind in all) {
      expect(preset.controls[kind], contains(NowPlayingControl.seek));
      expect(own.controls[kind], isNot(contains(NowPlayingControl.seek)));
      expect(own.controls[kind], contains(NowPlayingControl.playPause));
    }
  });

  test('a preset with one part replaced is the preset otherwise', () {
    const preset = NowPlayingPolicy.$Android;
    final own = preset.copyWith(hidesWhenLocked: true);
    expect(own.hidesWhenLocked, isTrue);
    expect(own.controls, preset.controls);
    expect(own.keepsAppAwake, preset.keepsAppAwake);
    expect(own.keepsScreenOn, preset.keepsScreenOn);
    expect(own.stepsNeedNeighbour, preset.stepsNeedNeighbour);
    expect(own.skipBy, preset.skipBy);
  });
}
