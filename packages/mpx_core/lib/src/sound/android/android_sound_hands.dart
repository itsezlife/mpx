import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/src/sound/android/android_sound_setup.dart';
import 'package:mpx_core/src/sound/platform/sound_hands_channel.dart';
import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';

/// The [SoundHands] of Android.
///
/// They own the app's one audio focus request, the device a conversation is
/// heard in, and the sensor at the earpiece, each set as [AndroidSoundSetup]
/// says for the decision. Every call is made on a thread of their own. No
/// permission is asked.
///
/// While nothing is asked of other apps ([AndroidSoundFocus.none]) the system
/// tells of no loss either; a headset pulled is told all the same.
///
/// The app has one sound, so it has one of these: the ones created last work
/// and any before them hear and give nothing more. The Flutter binding has to
/// be there first.
final class AndroidSoundHands implements SoundReflexHands {
  /// Creates the hands. [setupOf] replaces the setup of some or all
  /// decisions. A rest gives all of it back.
  AndroidSoundHands({
    AndroidSoundSetup Function(SoundDecision$Hold hold) setupOf =
        AndroidSoundSetup.of,
    @visibleForTesting MethodChannel channel = SoundHandsChannel.platform,
  }) : _setupOf = setupOf,
       _native = SoundHandsChannel(channel);

  /// The hands of this device, or null when it does not run Android.
  static AndroidSoundHands? open() => switch (defaultTargetPlatform) {
    TargetPlatform.android when !kIsWeb => AndroidSoundHands(),
    _ => null,
  };

  final AndroidSoundSetup Function(SoundDecision$Hold hold) _setupOf;
  final SoundHandsChannel _native;

  @override
  Stream<SoundSignal> get signals => _native.signals;

  @override
  Future<SoundApplied> apply(SoundDecision decision) =>
      _native.apply(decision, switch (decision) {
        SoundDecision$Rest() => const {},
        final SoundDecision$Hold hold => _wireOf(_setupOf(hold)),
      });

  static Map<String, Object?> _wireOf(AndroidSoundSetup setup) => {
    'focus': setup.focus.name,
    'usage': setup.usage.name,
    'content': setup.content.name,
    'devices': [for (final device in setup.devices) device.name],
    'deviceId': setup.deviceId,
  };

  /// See [SoundReflexHands.arm]. Outputs are made known natively, with
  /// `MpxSoundOutputs.add`.
  @override
  Future<void> arm(Map<SoundSystemEvent, Set<int>> pauses) =>
      _native.arm(pauses);

  @override
  Future<void> dispose() => _native.dispose();
}
