import 'package:meta/meta.dart';

/// A switch of the host's user settings that a rule may depend on.
enum SoundSwitch {
  /// "Pause music while recording".
  pauseWhileRecording,

  /// "Pause music while playing media": other apps pause, not only get
  /// quieter, when a voice or a round plays.
  pauseOthersForMessages,

  /// "Raise to listen": the phone at the ear plays through the earpiece.
  raiseToListen,

  /// "Raise to speak": the phone at the ear records.
  raiseToRecord,

  /// "Record with the headset's microphone".
  headsetMicrophone,
}

/// The host's user settings the sound policies read. The arbiter keeps none
/// of them: it reads them from the host each time a rule asks.
@immutable
final class SoundInputs {
  /// Creates the inputs. A switch that is not in [switches] is at the
  /// default of the `SoundPolicy` in use.
  const SoundInputs({
    this.switches = const {},
    this.outputDevice,
    this.inputDevice,
  });

  /// The switches the user has set.
  final Map<SoundSwitch, bool> switches;

  /// The output device the user chose, by the platform's id; null for the
  /// default one.
  final String? outputDevice;

  /// The microphone the user chose, by the platform's id; null for the
  /// default one.
  final String? inputDevice;

  /// Whether [input] is on; a switch nobody set is off.
  bool isOn(SoundSwitch input) => switches[input] ?? false;

  /// These inputs with [defaults] for the switches the user has not set.
  SoundInputs over(Map<SoundSwitch, bool> defaults) => SoundInputs(
    switches: {...defaults, ...switches},
    outputDevice: outputDevice,
    inputDevice: inputDevice,
  );
}
