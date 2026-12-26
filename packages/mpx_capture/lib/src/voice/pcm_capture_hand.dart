import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// What the user said to recording with the microphone.
enum MicrophonePermission {
  /// It may record.
  granted,

  /// It may not; asking again changes nothing.
  denied,

  /// The user has not been asked, or can be asked again.
  undecided,
}

/// A microphone the user can choose.
@immutable
final class MicrophoneDevice {
  /// Creates a device.
  const MicrophoneDevice({
    required this.id,
    required this.name,
    this.isDefault = false,
  });

  /// The platform's id, for [SoundInput.device].
  final String id;

  /// Its name, as the platform words it.
  final String name;

  /// Whether the platform records with it unless told otherwise.
  final bool isDefault;

  @override
  bool operator ==(Object other) =>
      other is MicrophoneDevice &&
      other.id == id &&
      other.name == name &&
      other.isDefault == isDefault;

  @override
  int get hashCode => Object.hash(id, name, isDefault);

  @override
  String toString() =>
      'MicrophoneDevice($id, $name${isDefault ? ', default' : ''})';
}

/// The platform side of voice capture: the microphone's permission, the list
/// of microphones and their sound.
///
/// It never touches the platform's sound state (a session, a focus, a route):
/// the sound arbiter's hands do. It encodes nothing.
///
/// ## Contract
///
/// - [open] fails with `CapturePermissionDenied` without access and with
///   `CaptureFailed` when no microphone opens. It never asks for access.
/// - A device that is gone is replaced by the default one.
/// - One feed is open at a time; the caller sees to it.
///
/// `PcmCaptureHandContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class PcmCaptureHand {
  /// What the user said so far. Asks nothing.
  Future<MicrophonePermission> access();

  /// Asks the user where that is still possible, and gives the answer. The
  /// camera is not asked for.
  Future<MicrophonePermission> requestAccess();

  /// The microphones there are. Without access a platform may give none, or
  /// give them without names.
  Future<List<MicrophoneDevice>> devices();

  /// Opens the microphone [input] names. Completes once sound flows.
  Future<PcmFeed> open({SoundInput input = const SoundInput.system()});
}

/// An open microphone.
abstract interface class PcmFeed {
  /// The sound: one channel at [OggOpusCodec.sampleRate], each sample -1 to 1,
  /// in blocks of any length, each its receiver's to keep.
  ///
  /// A single subscription; what comes before it is kept. It is done after
  /// [close]. When the device is lost it gives a `CaptureFailed` with
  /// `CaptureFailed.deviceLost` and is done.
  Stream<Float32List> get blocks;

  /// Closes the microphone. What was heard before comes through [blocks]
  /// first. Idempotent; completes once the device is free.
  Future<void> close();
}
