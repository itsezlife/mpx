import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/mpx_speech.dart';
import 'package:tinyasr/tinyasr.dart';

void main() {
  const android = SoundPlatform.android;
  const ios = SoundPlatform.ios;
  const desktop = SoundPlatform.desktop;
  const web = SoundPlatform.web;

  // What the rules of each platform make of a device: threads, the cores they
  // are held to, the beams of live speech and of a clip, and low effort.
  const twoFast = [500, 500, 500, 500, 980, 1024];
  const onePrime = [300, 300, 300, 300, 700, 700, 700, 1024];
  for (final (platform, device, processor, expected) in [
    (
      android,
      'two fast cores',
      const SpeechProcessor(cores: 6, capacities: twoFast),
      (2, {4, 5}, 4, 4, false),
    ),
    (
      android,
      'one core above the others',
      const SpeechProcessor(cores: 8, capacities: onePrime),
      (4, {4, 5, 6, 7}, 4, 4, false),
    ),
    (
      android,
      'six fast cores',
      const SpeechProcessor(cores: 6, capacities: [9, 9, 9, 9, 9, 9]),
      (4, {0, 1, 2, 3, 4, 5}, 4, 4, false),
    ),
    (
      android,
      'speeds that are not told',
      const SpeechProcessor(cores: 8),
      (4, <int>{}, 4, 4, false),
    ),
    (android, 'one core', const SpeechProcessor(), (1, <int>{}, 4, 4, false)),
    (
      android,
      'an old processor',
      const SpeechProcessor(cores: 8, isSlow: true),
      (4, <int>{}, 2, 2, true),
    ),
    (
      ios,
      'two cores for speed',
      const SpeechProcessor(cores: 6, performanceCores: 2),
      (2, <int>{}, 4, 4, false),
    ),
    (
      ios,
      'an old processor',
      const SpeechProcessor(cores: 6, performanceCores: 2, isSlow: true),
      (2, <int>{}, 2, 2, true),
    ),
    (
      desktop,
      'eight cores for speed',
      const SpeechProcessor(cores: 10, performanceCores: 8),
      (4, <int>{}, 4, 4, false),
    ),
    (
      desktop,
      'two cores',
      const SpeechProcessor(cores: 2),
      (2, <int>{}, 2, 2, false),
    ),
    (
      desktop,
      'fast and slow cores',
      const SpeechProcessor(cores: 6, capacities: twoFast),
      (2, <int>{}, 4, 4, false),
    ),
    (
      web,
      'eight threads, isolated',
      const SpeechProcessor(cores: 8),
      (4, <int>{}, 1, 2, false),
    ),
  ]) {
    test('${platform.name}, $device', () {
      final setup = SpeechEnginePolicy.of(platform).setupOn(processor);
      final SpeechEffort(:liveBeam, :clipBeam, :isLowCpu) = setup.effort;
      expect(
        (setup.threads, liveBeam, clipBeam, isLowCpu),
        (expected.$1, expected.$3, expected.$4, expected.$5),
      );
      expect(setup.cores, expected.$2);
    });
  }

  test('web, a page that is not isolated', () {
    final setup = SpeechEnginePolicy.web.setupOn(
      const SpeechProcessor(cores: 8),
      isOneThread: true,
    );
    expect(setup.threads, 1);
    expect(
      setup.effort,
      const SpeechEffort(liveBeam: 4, clipBeam: 1, isLowCpu: true),
    );
  });

  test('every platform: memory, heat, lengths and a second try', () {
    for (final platform in SoundPlatform.values) {
      final policy = SpeechEnginePolicy.of(platform);
      expect(
        (
          policy.unloadsAfter,
          policy.unloadsOnMemoryWarning,
          policy.clipsWaitForHeat,
          policy.longestClip,
          policy.longestContext,
          policy.retriesAfterCrash,
        ),
        (
          const Duration(seconds: 60),
          true,
          true,
          const Duration(minutes: 20),
          256,
          1,
        ),
        reason: platform.name,
      );
    }
  });

  test('a value is replaced, and one that may be null is taken away', () {
    final policy = SpeechEnginePolicy.android.copyWith(
      mostThreads: 1,
      unloadsAfter: () => null,
    );
    expect(policy.setupOn(const SpeechProcessor(cores: 8)).threads, 1);
    expect(policy.unloadsAfter, isNull);
    expect(policy.longestClip, const Duration(minutes: 20));
    expect(policy.holdsCores, isTrue);
  });

  group('what is written around the speech', () {
    final policy = SpeechEnginePolicy.desktop.copyWith(longestContext: 10);

    test('is cut between words', () {
      expect(
        policy.contextOf(
          const SpeechContext(
            title: 'Anna and Boris',
            caption: 'just right',
            description: 'ten chars. and more',
          ),
        ),
        const TinyasrContext(
          title: 'Anna and',
          caption: 'just right',
          description: 'ten chars.',
        ),
      );
    });

    test('is left out when nothing is there or its one word is too long', () {
      expect(policy.contextOf(const SpeechContext(title: '  ')), isNull);
      expect(
        policy.contextOf(SpeechContext(title: 'a' * 11, caption: 'b')),
        const TinyasrContext(caption: 'b'),
      );
    });
  });
}
