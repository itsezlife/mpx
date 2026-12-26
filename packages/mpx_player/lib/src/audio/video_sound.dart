import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// The sound of an app that plays only video: a [SoundArbiter] over the
/// platform's hands for a pool with no other participant beside it.
///
/// `NativePlayerBackend` makes one for a pool that is given no arbiter. An app
/// that also plays or records in another way has one arbiter for all of it
/// instead, and gives that to its pool.
abstract final class VideoSound {
  /// An arbiter under [policy], which whoever made it disposes. Null takes
  /// [policyOf] this platform: on Android a video plays over the music of
  /// another app, on iOS it takes the sound; a call pauses it and its end
  /// resumes it.
  static PolicySoundArbiter arbiter({SoundPolicy? policy}) =>
      PolicySoundArbiter(policy: policy ?? policyOf(_platform), hands: hands());

  /// The policy of a video app on [platform]; a value to change and give to
  /// [arbiter].
  static SoundPolicy policyOf(SoundPlatform platform) =>
      SoundPolicies.videoOnly(platform);

  /// The hands of this platform, with the audio session of iOS in its mode for
  /// films while only videos sound.
  static SoundHands hands() => switch (defaultTargetPlatform) {
    TargetPlatform.iOS ||
    TargetPlatform.macOS when !kIsWeb => AppleSoundHands(setupOf: appleSetupOf),
    _ => PlatformSoundHands.forPlatform() ?? _NoSoundHands(),
  };

  /// [AppleSoundSetup.of] in the mode for films while only videos sound.
  static AppleSoundSetup? appleSetupOf(SoundDecision decision) {
    final setup = AppleSoundSetup.of(decision);
    return switch (decision) {
      SoundDecision$Hold(:final kinds)
          when kinds.every((kind) => kind == SoundKind.videoSound) =>
        setup?.copyWith(mode: AppleSoundMode.moviePlayback),
      _ => setup,
    };
  }

  static SoundPlatform get _platform => switch (defaultTargetPlatform) {
    _ when kIsWeb => SoundPlatform.web,
    TargetPlatform.android => SoundPlatform.android,
    TargetPlatform.iOS => SoundPlatform.ios,
    _ => SoundPlatform.desktop,
  };
}

/// Hands for a platform that asks nobody who may sound.
final class _NoSoundHands implements SoundHands {
  bool _isDisposed = false;

  @override
  Future<SoundApplied> apply(SoundDecision decision) async =>
      _isDisposed ? SoundApplied.failed : SoundApplied.done;

  @override
  Stream<SoundSignal> get signals => const Stream.empty();

  @override
  Future<void> dispose() async => _isDisposed = true;
}
