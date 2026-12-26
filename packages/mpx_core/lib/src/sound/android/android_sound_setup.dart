import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/sound/sound_arbitration_policy.dart';
import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';
import 'package:mpx_core/src/sound/sound_output.dart';

/// What the app asks of the others on Android with its one focus request.
enum AndroidSoundFocus {
  /// Nothing: no focus is asked, and none is lost.
  none,

  /// The others stop for good.
  gain,

  /// The others pause and may go on after.
  gainTransient,

  /// The others pause and the system keeps quiet too, as for a recording.
  gainTransientExclusive,

  /// The others go on, quieter.
  gainTransientMayDuck,
}

/// What Android takes the sound for. It decides where it is heard and which
/// volume the buttons change.
enum AndroidSoundUsage {
  /// Media, heard in the loudspeaker or a headset.
  media,

  /// A conversation, heard in the earpiece unless another device is chosen.
  voiceCommunication,
}

/// What the sound is.
enum AndroidSoundContent {
  /// Someone speaks.
  speech,

  /// Music.
  music,

  /// The sound of a video.
  movie,
}

/// A kind of device a conversation is heard in.
enum AndroidSoundDevice {
  /// A headset with a microphone.
  headset,

  /// The earpiece.
  earpiece,

  /// The loudspeaker.
  speaker,
}

/// One setup of the app's sound on Android.
///
/// [of] is the default for each decision of the arbiter. A host changes it by
/// giving `AndroidSoundHands` another function, usually one that calls [of]
/// and then [copyWith].
@immutable
final class AndroidSoundSetup {
  /// Creates a setup.
  const AndroidSoundSetup({
    this.focus = AndroidSoundFocus.none,
    this.usage = AndroidSoundUsage.media,
    this.content = AndroidSoundContent.speech,
    this.devices = const [],
    this.deviceId,
  });

  /// The setup [hold] asks for.
  factory AndroidSoundSetup.of(SoundDecision$Hold hold) {
    final isCall = hold.kinds.contains(SoundKind.call);
    final isAtEar = hold.output is SoundOutput$Earpiece;
    final talks = isCall || (isAtEar && hold.input == null);
    return AndroidSoundSetup(
      focus: switch (hold.stance) {
        SoundStance.mix => AndroidSoundFocus.none,
        SoundStance.duckOthers => AndroidSoundFocus.gainTransientMayDuck,
        SoundStance.takeBriefly => AndroidSoundFocus.gainTransient,
        SoundStance.take => AndroidSoundFocus.gain,
      },
      usage: talks
          ? AndroidSoundUsage.voiceCommunication
          : AndroidSoundUsage.media,
      content: switch (hold.kinds.last) {
        SoundKind.videoSound => AndroidSoundContent.movie,
        SoundKind.music => AndroidSoundContent.music,
        _ => AndroidSoundContent.speech,
      },
      devices: [
        if (hold.input is SoundInput$Headset) AndroidSoundDevice.headset,
        if (talks)
          isAtEar ? AndroidSoundDevice.earpiece : AndroidSoundDevice.speaker,
      ],
      deviceId: switch (hold.output) {
        SoundOutput$Device(:final id) => id,
        _ => null,
      },
    );
  }

  /// What is asked of other apps.
  final AndroidSoundFocus focus;

  /// What the sound is taken for.
  final AndroidSoundUsage usage;

  /// What the sound is.
  final AndroidSoundContent content;

  /// The devices to talk through, the first that is connected; the system's
  /// choice when none is, or when this is empty.
  ///
  /// From Android 12 on. Before it only a headset is chosen, and only for an
  /// app that declares `MODIFY_AUDIO_SETTINGS`; the earpiece is then heard by
  /// [usage] alone.
  final List<AndroidSoundDevice> devices;

  /// The device to talk through whatever [devices] says, by the platform's
  /// id, while it is connected. From Android 12 on.
  final String? deviceId;

  /// A copy with the given values replaced.
  AndroidSoundSetup copyWith({
    AndroidSoundFocus? focus,
    AndroidSoundUsage? usage,
    AndroidSoundContent? content,
    List<AndroidSoundDevice>? devices,
    String? deviceId,
  }) => AndroidSoundSetup(
    focus: focus ?? this.focus,
    usage: usage ?? this.usage,
    content: content ?? this.content,
    devices: devices ?? this.devices,
    deviceId: deviceId ?? this.deviceId,
  );

  @override
  bool operator ==(Object other) =>
      other is AndroidSoundSetup &&
      other.focus == focus &&
      other.usage == usage &&
      other.content == content &&
      listEquals(other.devices, devices) &&
      other.deviceId == deviceId;

  @override
  int get hashCode =>
      Object.hash(focus, usage, content, Object.hashAll(devices), deviceId);

  @override
  String toString() =>
      'AndroidSoundSetup(${focus.name}, ${usage.name}, ${content.name}, '
      '${[for (final device in devices) device.name]}, device: $deviceId)';
}
