import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// How a voice is captured and encoded, as one replaceable value.
///
/// Which microphone records is the sound policy's
/// ([SoundRoutePolicy.inputOf]), since it depends on the host's settings.
@immutable
final class VoiceRecordPolicy {
  /// Creates a policy.
  const VoiceRecordPolicy({
    required this.encoder,
    this.startDelay = Duration.zero,
    this.startDelayAfterSound,
    this.silentHead = Duration.zero,
    this.fadeIn = Duration.zero,
    this.fadeOut = Duration.zero,
    this.levelWindow = const Duration(milliseconds: 32),
    this.fullLevel = 3600 / 32768,
    this.waveformLength = AudioWaveform.standardLength,
    this.waveformHeadroom = 1.8,
    this.waveformFloor = 2500 / 32768,
  }) : assert(fullLevel > 0, 'fullLevel must be positive.'),
       assert(waveformLength > 0, 'A waveform has one peak at least.'),
       assert(waveformHeadroom > 0, 'waveformHeadroom must be positive.'),
       assert(waveformFloor >= 0, 'waveformFloor cannot be negative.');

  /// The preset of [platform].
  factory VoiceRecordPolicy.of(SoundPlatform platform) => switch (platform) {
    SoundPlatform.android => android,
    SoundPlatform.ios => ios,
    SoundPlatform.desktop => desktop,
    SoundPlatform.web => web,
  };

  /// Android: the microphone opens after 50 ms, after 500 ms when something
  /// was playing.
  static const VoiceRecordPolicy android = VoiceRecordPolicy(
    encoder: OggOpusSettings(bitrate: 30720),
    startDelay: Duration(milliseconds: 50),
    startDelayAfterSound: Duration(milliseconds: 500),
  );

  /// iOS: the microphone opens at once.
  static const VoiceRecordPolicy ios = VoiceRecordPolicy(
    encoder: OggOpusSettings(bitrate: 30720),
  );

  /// The desktop: the microphone opens once a control had time to appear, and
  /// the click that started and ended the recording is not heard in it.
  static const VoiceRecordPolicy desktop = VoiceRecordPolicy(
    encoder: OggOpusSettings(bitrate: 32000),
    startDelay: Duration(milliseconds: 120),
    silentHead: Duration(milliseconds: 400),
    fadeIn: Duration(milliseconds: 300),
    fadeOut: Duration(milliseconds: 300),
  );

  /// The web: the microphone opens at once.
  static const VoiceRecordPolicy web = VoiceRecordPolicy(
    encoder: OggOpusSettings(bitrate: 32000),
  );

  /// How the file is encoded.
  final OggOpusSettings encoder;

  /// How long after the request the microphone opens.
  final Duration startDelay;

  /// The same when something of the app held the sound at the request; null
  /// for [startDelay].
  final Duration? startDelayAfterSound;

  /// How much of the beginning is made silent. It stays part of the file.
  final Duration silentHead;

  /// How long the sound takes to come up after [silentHead].
  final Duration fadeIn;

  /// How long the sound takes to go at the end of the file. As much is held
  /// back until the end is known, from the waveform too.
  final Duration fadeOut;

  /// How much sound one level is measured over.
  final Duration levelWindow;

  /// The loudness (the root of the mean square of the samples, 0 to 1) that is
  /// level 1.
  final double fullLevel;

  /// How many peaks the waveform of a recording has.
  final int waveformLength;

  /// How many average peaks high the waveform's full height is, so that one
  /// shout does not flatten the rest.
  final double waveformHeadroom;

  /// The quietest sample the waveform's full height may stand for, 0 to 1, so
  /// that noise is not drawn as speech.
  final double waveformFloor;

  /// A copy with the given values replaced. [startDelayAfterSound] is a
  /// function, since null is a value of it.
  VoiceRecordPolicy copyWith({
    OggOpusSettings? encoder,
    Duration? startDelay,
    ValueGetter<Duration?>? startDelayAfterSound,
    Duration? silentHead,
    Duration? fadeIn,
    Duration? fadeOut,
    Duration? levelWindow,
    double? fullLevel,
    int? waveformLength,
    double? waveformHeadroom,
    double? waveformFloor,
  }) => VoiceRecordPolicy(
    encoder: encoder ?? this.encoder,
    startDelay: startDelay ?? this.startDelay,
    startDelayAfterSound: startDelayAfterSound == null
        ? this.startDelayAfterSound
        : startDelayAfterSound(),
    silentHead: silentHead ?? this.silentHead,
    fadeIn: fadeIn ?? this.fadeIn,
    fadeOut: fadeOut ?? this.fadeOut,
    levelWindow: levelWindow ?? this.levelWindow,
    fullLevel: fullLevel ?? this.fullLevel,
    waveformLength: waveformLength ?? this.waveformLength,
    waveformHeadroom: waveformHeadroom ?? this.waveformHeadroom,
    waveformFloor: waveformFloor ?? this.waveformFloor,
  );
}
