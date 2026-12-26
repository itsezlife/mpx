import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:mpx_core/src/audio/audio_waveform.dart';

/// The seam to an Ogg/Opus codec: what a voice recorder writes with and a
/// player reads with where the system has no codec of its own.
///
/// The core has no implementation. A host constructs one from an optional
/// package and hands it, as this type, to the recorder and the player it
/// builds.
///
/// Sound is samples at [sampleRate], each -1 to 1; a position or a length
/// counts samples of one channel. A file is its bytes: where they come from
/// and go is the caller's. The work is done off the UI isolate or is short
/// enough to do there.
///
/// `OggOpusCodecContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class OggOpusCodec {
  /// Samples a second, of what goes in and what comes out.
  static const int sampleRate = 48000;

  /// Samples in one packet, 20 ms.
  static const int packetLength = 960;

  /// Whether it can work here. It never changes. Where it is false every
  /// method fails with [OggOpusFailed.unavailable].
  bool get isAvailable;

  /// Starts a new file of one channel.
  Future<OggOpusEncoder> startEncoder(OggOpusSettings settings);

  /// Opens [file] for reading, at its start.
  ///
  /// A file that ends early, such as one still being written, is read as far
  /// as it goes. One without any sound to read fails with
  /// [OggOpusFailed.unreadable].
  Future<OggOpusDecoder> openDecoder(Uint8List file);

  /// The waveform of [file], with [length] peaks: what an
  /// [AudioWaveformBuilder] makes of its samples.
  Future<AudioWaveform> waveformOf(
    Uint8List file, {
    int length = AudioWaveform.standardLength,
  });

  /// The part of [file] from the sample [start] up to [end], as a new file.
  ///
  /// The packets are copied, never encoded again, and the cut is exact to the
  /// sample. The range is held to the file; when nothing is left of it, this
  /// fails with [OggOpusFailed.emptyRange].
  Future<Uint8List> crop(
    Uint8List file, {
    required int start,
    required int end,
  });

  /// The sound of [files], one after another, as one file with one stream.
  ///
  /// The packets are copied, never encoded again, so a join can fall only
  /// between packets: each may add up to two packets of sound that a file's
  /// own ends hide. Files one stream cannot hold, with different numbers of
  /// channels or another gain, fail with [OggOpusFailed.mismatched].
  Future<Uint8List> join(List<Uint8List> files);
}

/// A file being written.
///
/// Every method gives the bytes that follow those given before; put together
/// they are the file. Calls are served in the order they were made, so a
/// caller need not wait for one to make the next.
abstract interface class OggOpusEncoder {
  /// Takes the next [samples], any number of them. The bytes may be empty:
  /// they come a page at a time ([OggOpusSettings.pageDuration]).
  Future<Uint8List> add(Float32List samples);

  /// Ends the page under way, so that the bytes so far are a file with all
  /// but the last moment (less than two packets) of what was added.
  ///
  /// For a pause. The next [add] goes on with no gap, and nothing is lost:
  /// the last moment comes with the bytes after.
  Future<Uint8List> flush();

  /// Ends the file, to the sample: it is as long as what was added. The
  /// encoder is closed.
  Future<Uint8List> finish();

  /// Gives the file up and releases the encoder. Does nothing when it is
  /// closed; any other call then throws a [StateError].
  Future<void> close();
}

/// A file being read. Calls are served in the order they were made.
abstract interface class OggOpusDecoder {
  /// How many channels the samples of [read] have, interleaved: 1 or 2. A
  /// file with more is mixed down to 2.
  int get channels;

  /// How many samples long the file is.
  int get length;

  /// Where the next [read] begins once the calls made so far are served.
  int get position;

  /// The next [count] samples of each channel; fewer only at the end of the
  /// file, and none when it is reached.
  Future<Float32List> read(int count);

  /// Goes to the sample [position], held to the file. The next [read] gives
  /// what it would have given had everything before been read.
  Future<void> seek(int position);

  /// Releases the file. Does nothing when it is closed; any other call then
  /// throws a [StateError].
  Future<void> close();
}

/// What the encoder favours.
enum OggOpusTuning {
  /// Sound as it was, speech and music alike.
  audio,

  /// Speech that is easy to understand.
  voice,
}

/// How a file is encoded.
@immutable
final class OggOpusSettings {
  /// Creates the settings.
  const OggOpusSettings({
    required this.bitrate,
    this.tuning = OggOpusTuning.audio,
    this.pageDuration = const Duration(seconds: 1),
  }) : assert(bitrate >= 6000 && bitrate <= 510000, 'bitrate out of range');

  /// Bits a second the sound aims at, 6000 to 510000.
  final int bitrate;

  /// What the encoder favours.
  final OggOpusTuning tuning;

  /// How much sound a page of the file holds: one packet at least, however
  /// short this is, and as much as a page can.
  ///
  /// A page has a head of its own. Short pages let a reader follow the file
  /// more closely while it grows and cost bytes: with one packet a page, more
  /// than a third over a voice's bitrate. [OggOpusEncoder.flush] ends a page
  /// early where that is wanted once.
  final Duration pageDuration;

  @override
  bool operator ==(Object other) =>
      other is OggOpusSettings &&
      other.bitrate == bitrate &&
      other.tuning == tuning &&
      other.pageDuration == pageDuration;

  @override
  int get hashCode => Object.hash(bitrate, tuning, pageDuration);

  @override
  String toString() =>
      'OggOpusSettings($bitrate bit/s, ${tuning.name}, a page $pageDuration)';
}

/// A file could not be written, read or changed.
final class OggOpusFailed implements Exception {
  /// Creates the failure.
  const OggOpusFailed(this.code, {this.cause});

  /// The [code] where there is no codec ([OggOpusCodec.isAvailable]).
  static const String unavailable = 'unavailable';

  /// The [code] of bytes that are not a readable Ogg/Opus file.
  static const String unreadable = 'unreadable';

  /// The [code] of a crop that leaves nothing.
  static const String emptyRange = 'emptyRange';

  /// The [code] of files that cannot be one file.
  static const String mismatched = 'mismatched';

  /// The [code] of work this implementation does not do.
  static const String unsupported = 'unsupported';

  /// The [code] of a codec that broke down.
  static const String codec = 'codec';

  /// A short, stable reason free of user content: one of the constants here,
  /// or the implementation's own.
  final String code;

  /// The underlying error, for logs.
  final Object? cause;

  @override
  String toString() =>
      cause == null ? 'OggOpusFailed($code)' : 'OggOpusFailed($code, $cause)';
}
