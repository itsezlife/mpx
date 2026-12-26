import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

void main() {
  const presets = {
    SoundPlatform.android: SharedPlayerPolicy.$Android,
    SoundPlatform.ios: SharedPlayerPolicy.$IOS,
    SoundPlatform.desktop: SharedPlayerPolicy.$Desktop,
    SoundPlatform.web: SharedPlayerPolicy.$Web,
  };
  const voice = SoundKind.voiceMessage;
  const round = SoundKind.roundMessage;
  const music = SoundKind.music;
  Duration of(int milliseconds) => Duration(milliseconds: milliseconds);

  // One line per value of the shared player's table: Android, iOS, desktop,
  // web.
  final values =
      <String, (Object? Function(SharedPlayerPolicy), List<Object?>)>{
        'V-21 must be whole': (
          (policy) => policy.needsWhole,
          [
            {voice},
            {voice},
            <SoundKind>{},
            {voice},
          ],
        ),
        for (final (name, kind, expected) in [
          ('voice', voice, ['atOnce', 'onceWhole', 'never', 'never']),
          ('round', round, ['atOnce', 'onceWhole', 'never', 'never']),
          ('music', music, ['atOnce', 'onceWhole', 'never', 'never']),
        ])
          'V-40 the item after $name is fetched': (
            (policy) => policy.fetchesNextOf(kind).name,
            expected,
          ),
        'V-28 pitch when faster': (
          (policy) => policy.pitchWhenFaster,
          [0.98, 1.0, 1.0, 1.0],
        ),
        'V-33 a volume of the app': (
          (policy) => policy.volume.isOwn,
          [false, false, true, true],
        ),
        'V-33 the volume at first': (
          (policy) => policy.volume.initial,
          [1.0, 1.0, 0.9, 1.0],
        ),
        'V-33 the gain at half': (
          (policy) => policy.volume.gainOf(0.5),
          [0.5, 0.5, 0.125, 0.5],
        ),
        'V-33 the loudest voice': (
          (policy) => policy.volume.loudestOf(voice),
          [1.0, 1.0, 1.0, 2.0],
        ),
        'V-33 the loudest music': (
          (policy) => policy.volume.loudestOf(music),
          [1.0, 1.0, 1.0, 1.0],
        ),
        for (final (name, kind, start, resume, pause, stop) in [
          (
            'voice',
            voice,
            [0, 0, 0, 0],
            [0, 250, 500, 0],
            [0, 250, 0, 0],
            [0, 0, 500, 0],
          ),
          (
            'round',
            round,
            [0, 0, 0, 0],
            [0, 0, 500, 0],
            [0, 0, 0, 0],
            [0, 0, 500, 0],
          ),
          (
            'music',
            music,
            [300, 0, 0, 0],
            [300, 250, 500, 0],
            [300, 250, 0, 0],
            [300, 0, 500, 0],
          ),
        ]) ...{
          'P-48 $name fades in on start': (
            (policy) => policy.fades.of(kind).start,
            [...start.map(of)],
          ),
          'P-48 $name fades in on resume': (
            (policy) => policy.fades.of(kind).resume,
            [...resume.map(of)],
          ),
          'P-48 $name fades out on pause': (
            (policy) => policy.fades.of(kind).pause,
            [...pause.map(of)],
          ),
          'P-48 $name fades out on stop': (
            (policy) => policy.fades.of(kind).stop,
            [...stop.map(of)],
          ),
        },
        'P-48 no pause fade with less left': (
          (policy) => policy.fades.pauseNeeds,
          [of(1000), of(0), of(0), of(0)],
        ),
        'P-48 pause fade in the foreground only': (
          (policy) => policy.fades.pauseNeedsForeground,
          [true, false, false, false],
        ),
        'P-46 at zero volume': (
          (policy) => policy.silence,
          const [
            PlaybackSilenceNotice.systemPanel(every: Duration(seconds: 5)),
            PlaybackSilenceNotice.notice(lasts: Duration(seconds: 4)),
            PlaybackSilenceNotice.none(),
            PlaybackSilenceNotice.none(),
          ],
        ),
        'P-15 leaving the owner, voice': (
          (policy) => policy.whenOwnerLeavesOf(voice),
          List.filled(4, PlaybackLeaving.goesOn),
        ),
        'P-15 leaving the owner, round': (
          (policy) => policy.whenOwnerLeavesOf(round),
          List.filled(4, PlaybackLeaving.goesOn),
        ),
        'P-15 leaving the owner, music': (
          (policy) => policy.whenOwnerLeavesOf(music),
          List.filled(4, PlaybackLeaving.goesOn),
        ),
        'P-15 in the background': (
          (policy) => policy.inBackground,
          List.filled(4, {voice, round, music}),
        ),
        'P-12 the voice queue ends': (
          (policy) => policy.atQueueEndOf(PlaybackSlotKind.voice),
          List.filled(4, PlaybackQueueEnd.leaves),
        ),
        'M-17 the music queue ends': (
          (policy) => policy.atQueueEndOf(PlaybackSlotKind.music),
          [
            PlaybackQueueEnd.staysAtStart,
            PlaybackQueueEnd.staysAtStart,
            PlaybackQueueEnd.leaves,
            PlaybackQueueEnd.leaves,
          ],
        ),
        'M-07 cancelling its download stops it': (
          (policy) => policy.stopsWithItsDownload,
          [true, false, false, false],
        ),
        'M-37 the lock stops': (
          (policy) => policy.stopsWhenLocked,
          [
            {round},
            <SoundKind>{},
            <SoundKind>{},
            <SoundKind>{},
          ],
        ),
      };

  values.forEach((row, value) {
    final (read, wanted) = value;
    for (final platform in SoundPlatform.values) {
      test('$row, ${platform.name}', () {
        expect(read(presets[platform]!), wanted[platform.index]);
      });
    }
  });

  test('the preset of a platform is found by it', () {
    for (final MapEntry(key: platform, value: preset) in presets.entries) {
      expect(SharedPlayerPolicy.of(platform), same(preset));
    }
  });

  test('a host replaces one value and keeps the rest', () {
    final policy = SharedPlayerPolicy.$Android.copyWith(
      whenOwnerLeaves: {round: PlaybackLeaving.stops},
    );
    expect(policy.whenOwnerLeavesOf(round), PlaybackLeaving.stops);
    expect(policy.whenOwnerLeavesOf(voice), PlaybackLeaving.goesOn);
    expect(policy.fades, SharedPlayerPolicy.$Android.fades);
  });

  group('P-45 a volume key starts', () {
    const half = PlaybackSighting('half', share: 0.5, isListened: false);
    const heard = PlaybackSighting('heard', share: 1, isListened: true);
    const fresh = PlaybackSighting('fresh', share: 0.8, isListened: false);

    test('the first visible one on Android, whatever else sounds', () {
      const rule = PlaybackVolumeKeyRule.$Android;
      expect(rule.pick(const [half, heard, fresh], isAtRest: false), 'half');
      expect(
        rule.pick(const <PlaybackSighting<String>>[], isAtRest: true),
        null,
      );
    });

    test('on iOS an unlistened one over 70 % visible, else a listened', () {
      const rule = PlaybackVolumeKeyRule.$IOS;
      expect(rule.pick(const [half, heard, fresh], isAtRest: true), 'fresh');
      expect(rule.pick(const [half, heard], isAtRest: true), 'heard');
      expect(rule.pick(const [half], isAtRest: true), null);
      expect(rule.pick(const [fresh], isAtRest: false), null);
    });

    test('nothing on the desktop and the web', () {
      expect(SharedPlayerPolicy.$Desktop.volumeKey, null);
      expect(SharedPlayerPolicy.$Web.volumeKey, null);
      expect(
        SharedPlayerPolicy.$Android.volumeKey,
        PlaybackVolumeKeyRule.$Android,
      );
      expect(SharedPlayerPolicy.$IOS.volumeKey, PlaybackVolumeKeyRule.$IOS);
    });
  });
}
