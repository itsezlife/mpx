import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

/// The values of the queue's table, one case per value and platform.
void main() {
  const normal = PlaybackOrder.normal;
  const reversed = PlaybackOrder.reversed;
  const shuffled = PlaybackOrder.shuffled;
  const off = PlaybackRepeat.off;
  const all = PlaybackRepeat.all;
  const one = PlaybackRepeat.one;
  const older = PlaybackEnd.oldest;
  const newer = PlaybackEnd.newest;

  void value<T>(
    String name,
    T Function(PlaybackQueuePolicy policy) read, {
    required T android,
    required T ios,
    required T desktop,
    required T web,
  }) {
    for (final (platform, expected) in [
      (SoundPlatform.android, android),
      (SoundPlatform.ios, ios),
      (SoundPlatform.desktop, desktop),
      (SoundPlatform.web, web),
    ]) {
      test('$name, ${platform.name}', () {
        expect(read(PlaybackQueuePolicy.of(platform)), expected);
      });
    }
  }

  (int, int, int) reachOf(PlaybackQueueRules rules) =>
      (rules.reach.atHand, rules.reach.page, rules.reach.margin);

  group('V-22 how far a queue reaches: at hand, a page, its margin', () {
    value(
      'voice',
      (policy) => reachOf(policy.voice),
      android: (1000, 0, 1),
      ios: (0, 10, 10),
      desktop: (0, 32, 4),
      web: (1000, 10, 5),
    );
    value(
      'music',
      (policy) => reachOf(policy.music),
      android: (1000, 50, 10),
      ios: (0, 10, 10),
      desktop: (0, 32, 4),
      web: (1000, 10, 5),
    );
  });

  group('V-23 unlistened only', () {
    value(
      'voice',
      (policy) => policy.voice.listened,
      android: {PlaybackStart.raised: PlaybackListened.passesOver},
      ios: const <PlaybackStart, PlaybackListened>{},
      desktop: const <PlaybackStart, PlaybackListened>{},
      web: const <PlaybackStart, PlaybackListened>{},
    );
  });

  group('V-36 order', () {
    value(
      'next in voice',
      (policy) => policy.voice.next,
      android: newer,
      ios: newer,
      desktop: newer,
      web: newer,
    );
    value(
      'next in music',
      (policy) => policy.music.next,
      android: older,
      ios: older,
      desktop: newer,
      web: newer,
    );
    value(
      'offered for music',
      (policy) => policy.music.orders,
      android: [normal, reversed, shuffled],
      ios: [normal, reversed, shuffled],
      desktop: [normal, reversed, shuffled],
      web: [normal],
    );
    value(
      'offered for voice',
      (policy) => policy.voice.orders,
      android: [normal],
      ios: [normal],
      desktop: [normal],
      web: [normal],
    );
    value(
      'shuffle: its reach, a new round',
      (policy) =>
          (policy.music.shuffle.reach, policy.music.shuffle.newRoundApart),
      android: (2000, null),
      ios: (10000, 0),
      desktop: (10000, 16),
      web: (10000, 16),
    );
  });

  group('V-37 repeat and the ends', () {
    value(
      'offered for music',
      (policy) => policy.music.repeats,
      android: [off, all, one],
      ios: [off, one, all],
      desktop: [off, one, all],
      web: [off, all, one],
    );
    value(
      'offered for voice',
      (policy) => policy.voice.repeats,
      android: [off],
      ios: [off],
      desktop: [off],
      web: [off],
    );
    value(
      'the user goes round the ends: voice, music',
      (policy) => (policy.voice.wrapsWhenAsked, policy.music.wrapsWhenAsked),
      android: (false, true),
      ios: (false, false),
      desktop: (false, false),
      web: (false, false),
    );
    value(
      'goes on by itself: voice, music',
      (policy) => (policy.voice.goesOn, policy.music.goesOn),
      android: (true, true),
      ios: (true, true),
      desktop: (true, true),
      web: (true, true),
    );
  });

  group('V-38 previous and scan', () {
    const five = Duration(seconds: 5);
    value(
      'previous starts over past: voice, music',
      (policy) => (policy.voice.restartsPast, policy.music.restartsPast),
      android: (null, five * 2),
      ios: (null, five),
      desktop: (null, null),
      web: (five, five),
    );
    value(
      'scan of music: forward, back, a seek each',
      (policy) => switch (policy.music.scan) {
        null => null,
        final scan => '${scan.forward} ${scan.back} ${scan.seeksEvery}',
      },
      android: '[4.0, 7.0, 13.0] [3.0, 6.0, 12.0] 0:00:00.200000',
      ios: '[4.0, 8.0, 16.0] [8.0, 16.0, 32.0] 0:00:00.100000',
      desktop: null,
      web: null,
    );
    value(
      'scan of music: after, and steps',
      (policy) => (policy.music.scan?.after, policy.music.scan?.stepsEvery),
      android: (const Duration(milliseconds: 300), const Duration(seconds: 2)),
      ios: (const Duration(milliseconds: 300), const Duration(seconds: 2)),
      desktop: (null, null),
      web: (null, null),
    );
    value(
      'voice has no scan',
      (policy) => policy.voice.scan,
      android: null,
      ios: null,
      desktop: null,
      web: null,
    );
  });

  test('a host replaces one rule and keeps the rest', () {
    final policy = PlaybackQueuePolicy.$Android.copyWith(
      music: PlaybackQueuePolicy.$Android.music.copyWith(
        next: newer,
        restartsPast: () => null,
        scan: () => null,
      ),
    );
    expect(policy.of(PlaybackSlotKind.music).next, newer);
    expect(policy.music.restartsPast, isNull);
    expect(policy.music.scan, isNull);
    expect(policy.music.wrapsWhenAsked, isTrue);
    expect(
      policy.of(PlaybackSlotKind.voice),
      PlaybackQueuePolicy.$Android.voice,
    );
  });
}
