import 'package:meta/meta.dart';

/// Where a claim wishes to be heard.
@immutable
sealed class SoundOutput {
  const SoundOutput();

  /// Wherever the platform's route policy sends it.
  const factory SoundOutput.system() = SoundOutput$System;

  /// The loudspeaker, or a headset when one is connected.
  const factory SoundOutput.speakerUnlessHeadset() =
      SoundOutput$SpeakerUnlessHeadset;

  /// The earpiece.
  const factory SoundOutput.earpiece() = SoundOutput$Earpiece;

  /// The device the platform knows as [id].
  const factory SoundOutput.device(String id) = SoundOutput$Device;
}

/// See [SoundOutput.system].
final class SoundOutput$System extends SoundOutput {
  /// Creates the output.
  const SoundOutput$System();

  @override
  bool operator ==(Object other) => other is SoundOutput$System;

  @override
  int get hashCode => (SoundOutput$System).hashCode;

  @override
  String toString() => 'SoundOutput.system()';
}

/// See [SoundOutput.speakerUnlessHeadset].
final class SoundOutput$SpeakerUnlessHeadset extends SoundOutput {
  /// Creates the output.
  const SoundOutput$SpeakerUnlessHeadset();

  @override
  bool operator ==(Object other) => other is SoundOutput$SpeakerUnlessHeadset;

  @override
  int get hashCode => (SoundOutput$SpeakerUnlessHeadset).hashCode;

  @override
  String toString() => 'SoundOutput.speakerUnlessHeadset()';
}

/// See [SoundOutput.earpiece].
final class SoundOutput$Earpiece extends SoundOutput {
  /// Creates the output.
  const SoundOutput$Earpiece();

  @override
  bool operator ==(Object other) => other is SoundOutput$Earpiece;

  @override
  int get hashCode => (SoundOutput$Earpiece).hashCode;

  @override
  String toString() => 'SoundOutput.earpiece()';
}

/// See [SoundOutput.device].
final class SoundOutput$Device extends SoundOutput {
  /// Creates the output.
  const SoundOutput$Device(this.id);

  /// The platform's id of the device.
  final String id;

  @override
  bool operator ==(Object other) =>
      other is SoundOutput$Device && other.id == id;

  @override
  int get hashCode => Object.hash(SoundOutput$Device, id);

  @override
  String toString() => 'SoundOutput.device($id)';
}

/// Which microphone records.
@immutable
sealed class SoundInput {
  const SoundInput();

  /// The platform's default one.
  const factory SoundInput.system() = SoundInput$System;

  /// The headset's while one is connected, else the default one.
  const factory SoundInput.headset() = SoundInput$Headset;

  /// The device the platform knows as [id], the default one when it is gone.
  const factory SoundInput.device(String id) = SoundInput$Device;
}

/// See [SoundInput.system].
final class SoundInput$System extends SoundInput {
  /// Creates the input.
  const SoundInput$System();

  @override
  bool operator ==(Object other) => other is SoundInput$System;

  @override
  int get hashCode => (SoundInput$System).hashCode;

  @override
  String toString() => 'SoundInput.system()';
}

/// See [SoundInput.headset].
final class SoundInput$Headset extends SoundInput {
  /// Creates the input.
  const SoundInput$Headset();

  @override
  bool operator ==(Object other) => other is SoundInput$Headset;

  @override
  int get hashCode => (SoundInput$Headset).hashCode;

  @override
  String toString() => 'SoundInput.headset()';
}

/// See [SoundInput.device].
final class SoundInput$Device extends SoundInput {
  /// Creates the input.
  const SoundInput$Device(this.id);

  /// The platform's id of the device.
  final String id;

  @override
  bool operator ==(Object other) =>
      other is SoundInput$Device && other.id == id;

  @override
  int get hashCode => Object.hash(SoundInput$Device, id);

  @override
  String toString() => 'SoundInput.device($id)';
}
