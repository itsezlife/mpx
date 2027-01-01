import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/mpx_speech.dart';

void main() {
  for (final (platform, preset, fetchesForLikely) in [
    (SoundPlatform.android, LiveSpeechPolicy.android, true),
    (SoundPlatform.ios, LiveSpeechPolicy.ios, false),
    (SoundPlatform.desktop, LiveSpeechPolicy.desktop, true),
    (SoundPlatform.web, LiveSpeechPolicy.web, true),
  ]) {
    test('${platform.name} has its own', () {
      final policy = LiveSpeechPolicy.of(platform);
      expect(policy, same(preset));
      expect(policy.fetchesForLikely, fetchesForLikely);
      expect(policy.kept, const Duration(minutes: 10));
      expect(policy.renewsAfter, const Duration(seconds: 12));
      expect(policy.silenceBefore, const Duration(milliseconds: 250));
    });
  }

  test('a copy keeps what it is not given, and can take away', () {
    final policy = LiveSpeechPolicy.ios.copyWith(
      kept: () => null,
      renewsAfter: () => null,
    );
    expect(policy.kept, isNull);
    expect(policy.renewsAfter, isNull);
    expect(policy.fetchesForLikely, isFalse);
    expect(policy.copyWith(fetchesForLikely: true).kept, isNull);
  });
}
