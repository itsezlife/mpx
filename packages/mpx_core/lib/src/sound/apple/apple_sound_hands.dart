import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/src/sound/apple/apple_sound_setup.dart';
import 'package:mpx_core/src/sound/platform/sound_hands_channel.dart';
import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';
import 'package:mpx_core/src/sound/sound_output.dart';

/// The [SoundHands] of iOS and macOS.
///
/// On iOS they own the app's one audio session: its category, mode and
/// options, whether it is active, the loudspeaker and the microphone, each set
/// as [AppleSoundSetup] says for the decision. Every call is made on one queue
/// of their own, since turning the session on or off can take a fifth of a
/// second.
///
/// macOS has no session: every decision is given, and an output that goes
/// away is reported. Whoever plays opens the chosen device itself.
///
/// The app has one session, so it has one of these: the ones created last work
/// and any before them hear and give nothing more. The Flutter binding has to
/// be there first.
final class AppleSoundHands implements SoundReflexHands {
  /// Creates the hands. [setupOf] replaces the setup of some or all
  /// decisions; null from it leaves the session as it is set.
  AppleSoundHands({
    AppleSoundSetup? Function(SoundDecision decision) setupOf =
        AppleSoundSetup.of,
    @visibleForTesting MethodChannel channel = SoundHandsChannel.platform,
  }) : _setupOf = setupOf,
       _native = SoundHandsChannel(channel);

  /// The hands of this device, or null when it runs neither iOS nor macOS.
  static AppleSoundHands? open() => switch (defaultTargetPlatform) {
    TargetPlatform.iOS ||
    TargetPlatform.macOS when !kIsWeb => AppleSoundHands(),
    _ => null,
  };

  final AppleSoundSetup? Function(SoundDecision decision) _setupOf;
  final SoundHandsChannel _native;

  @override
  Stream<SoundSignal> get signals => _native.signals;

  @override
  Future<SoundApplied> apply(SoundDecision decision) {
    final setup = _setupOf(decision);
    return _native.apply(decision, {
      'category': setup?.category.name,
      'mode': setup?.mode.name,
      'options': [...?setup?.options.map((option) => option.name)],
      'speaker': setup?.prefersSpeaker ?? false,
      'headsetInput': setup?.input is SoundInput$Headset,
      'inputId': switch (setup?.input) {
        SoundInput$Device(:final id) => id,
        _ => null,
      },
    });
  }

  /// See [SoundReflexHands.arm].
  ///
  /// Outputs are made known natively, with `MpxSoundOutputs.add`. On iOS the
  /// UI isolate runs on the main thread and the system tells of an
  /// interruption there too, so against a busy one this helps only when the
  /// output goes away.
  @override
  Future<void> arm(Map<SoundSystemEvent, Set<int>> pauses) =>
      _native.arm(pauses);

  @override
  Future<void> dispose() => _native.dispose();
}
