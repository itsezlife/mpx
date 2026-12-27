import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:mpx_core/src/sound/device/sound_device_layer_vm.dart'
    if (dart.library.js_interop) 'package:mpx_core/src/sound/device/sound_device_layer_js.dart'
    as environment_specific;

/// The desktop's sound devices: one output that mixes everything the app
/// plays through it, and one input. An app opens one layer, so that it never
/// has a second device open.
///
/// Which device is used is the sound arbiter's to say, through
/// `DesktopSoundHands`. Whatever plays or records only adds a source
/// ([play], [attach]) or asks for what is recorded ([record]).
///
/// ## Contract
///
/// - Nothing is thrown and no future fails. No call waits for a device.
/// - The output is open while it is held ([holdOutput]) or a source sounds,
///   and for [closesAfter] beyond that.
/// - A device that is not there any more is replaced by the system's default
///   one. When none can be opened, every source ends unheard.
/// - A [SoundSource] always ends, on [dispose] at the latest.
///
/// `SoundDeviceLayerContract` (in `testing.dart`) holds every implementation
/// to this.
abstract interface class SoundDeviceLayer {
  /// Opens the layer, or answers null where the app has none: on the phones
  /// and the web, and on a Mac unless its build asks for one.
  ///
  /// The devices of a [isSilent] layer take the time of real ones and are
  /// heard by nobody; it is for tests. A device that takes longer than [limit]
  /// to open counts as one that cannot be opened: some hang for good.
  static SoundDeviceLayer? open({
    bool isSilent = false,
    Duration closesAfter = defaultClosesAfter,
    Duration limit = defaultLimit,
  }) => environment_specific.$openSoundDeviceLayer(
    isSilent: isSilent,
    closesAfter: closesAfter,
    limit: limit,
  );

  /// The values a second of one channel, in and out.
  static const int sampleRate = 48000;

  /// How long the output stays open without a sound unless told otherwise.
  static const Duration defaultClosesAfter = Duration(milliseconds: 500);

  /// How long a device may take to open unless told otherwise.
  static const Duration defaultLimit = Duration(seconds: 3);

  /// How long the output stays open without a sound.
  Duration get closesAfter;

  /// What happens to the devices. A broadcast stream.
  Stream<SoundDeviceEvent> get events;

  /// The devices of [kind] that are there now, as the system lists them.
  Future<List<SoundDevice>> devices(SoundDeviceKind kind);

  /// Opens the output on the device [id], the system's default one for null,
  /// and keeps it open until [releaseOutput]. What sounds goes on there. False
  /// when no output can be opened.
  Future<bool> holdOutput(String? id);

  /// No longer keeps the output open. Its device stays the one to use.
  void releaseOutput();

  /// Whether the output is open.
  bool get isOutputOpen;

  /// How long a sound handed to the output is on its way until it is heard, as
  /// far as the layer knows: what its device holds. Zero while none is open.
  Duration get outputDelay;

  /// Which input the next recording uses, the system's default one for null.
  // Not a field that is read: a name for an action.
  // ignore: use_setters_to_change_properties
  void chooseInput(String? id);

  /// Reads a whole sound [file] (WAV, MP3 or FLAC) into samples for [play], of
  /// one channel or two, off the calling isolate. No device is opened.
  ///
  /// Null for a file that cannot be read, and for one [longest] does not hold:
  /// a small file may be a very long silence.
  Future<SoundSamples?> decode(
    Uint8List file, {
    Duration longest = const Duration(minutes: 10),
  });

  /// Plays [samples] once, [channels] (1 or 2) values a frame at
  /// [sampleRate], beside everything else that sounds.
  SoundSource play(Float32List samples, {int channels = 1, double gain = 1});

  /// Adds a source that a native function fills: `mpx_sound_read_fn` in
  /// `native/device/include/mpx_sound_device.h` at the address [read], called
  /// with [user] on the device's thread. It is not called any more once the
  /// source has ended.
  SoundSource attach({required int read, required int user, double gain = 1});

  /// Opens the input. Null when it cannot be opened, or records already.
  Future<SoundRecording?> record();

  /// Ends every source and recording and closes the devices. Idempotent.
  Future<void> dispose();
}

/// What [SoundDeviceLayer.decode] read.
@immutable
final class SoundSamples {
  /// Creates the samples.
  const SoundSamples(this.values, {this.channels = 1});

  /// The values, [channels] of them a frame, at [SoundDeviceLayer.sampleRate].
  final Float32List values;

  /// 1 or 2.
  final int channels;

  /// How many samples of one channel it is long.
  int get frames => values.length ~/ channels;
}

/// Something that sounds through a [SoundDeviceLayer].
abstract interface class SoundSource {
  /// Completes when it is over, with false when it was not heard: there was no
  /// output, or too much sounds already.
  Future<bool> get ended;

  /// Takes it to [gain] over [fade].
  void setGain(double gain, {Duration fade = Duration.zero});

  /// Ends it, without a click. Harmless when it is over.
  void stop();
}

/// What the input records, until [stop].
abstract interface class SoundRecording {
  /// The samples, one channel at [SoundDeviceLayer.sampleRate], in blocks of
  /// any size as they come. Has one listener. Ends with [stop], and by itself
  /// when the device is gone, after a [SoundDeviceEvent.inputLost].
  Stream<Float32List> get blocks;

  /// Closes the input. Idempotent.
  Future<void> stop();
}

/// Which way a device goes.
enum SoundDeviceKind {
  /// It plays.
  output,

  /// It records.
  input,
}

/// What happened to a device, in one vocabulary for every system.
enum SoundDeviceEvent {
  /// The output stopped by itself: unplugged, or its service gone.
  outputLost,

  /// The output follows the system's default device, which became another.
  /// What sounds went along.
  outputMoved,

  /// The input stopped by itself.
  inputLost,
}

/// A device the system lists.
@immutable
final class SoundDevice {
  /// Creates the description of a device.
  const SoundDevice({
    required this.id,
    required this.name,
    this.isDefault = false,
  });

  /// What the system knows it by, as text to be stored: the id a
  /// `SoundInputs.outputDevice` or `inputDevice` carries.
  final String id;

  /// What its user calls it.
  final String name;

  /// Whether the system uses it when no other is asked for.
  final bool isDefault;

  @override
  bool operator ==(Object other) =>
      other is SoundDevice &&
      other.id == id &&
      other.name == name &&
      other.isDefault == isDefault;

  @override
  int get hashCode => Object.hash(id, name, isDefault);

  @override
  String toString() => 'SoundDevice($name, default: $isDefault)';
}
