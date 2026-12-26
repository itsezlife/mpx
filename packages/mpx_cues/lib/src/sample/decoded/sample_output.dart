import 'dart:typed_data';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_cues/src/android/android_sample_setup.dart';
import 'package:mpx_cues/src/channel/channel_sample_output.dart';
import 'package:mpx_cues/src/sample/desktop/mixed_sample_output.dart';
import 'package:mpx_cues/src/sample/sample_hands.dart';
import 'package:mpx_cues/src/sample/sample_player.dart';
import 'package:mpx_cues/src/sample/web/web_sample_output_vm.dart'
    if (dart.library.js_interop) 'package:mpx_cues/src/sample/web/web_sample_output_js.dart'
    as environment_specific;

/// Where samples are played: a sound file is read whole, once, and what comes
/// of it is played as often as asked. `DecodedSampleHands` does the rest.
///
/// ## Contract
///
/// - A [SampleVoice] always ends, on [dispose] at the latest.
/// - [play] never throws and never waits. Where the platform does not let it
///   sound, its voice ends with false.
abstract interface class SampleOutput<S extends Object> {
  /// The output of the desktop: samples are mixed into [layer], the one that
  /// plays everything else of the app, so no second device is opened. The
  /// layer stays its owner's.
  ///
  /// Reads WAV, MP3 and FLAC, and Ogg/Opus where [codec] is given and works.
  /// A sound longer than [longest] is not read.
  static SampleOutput<SoundSamples> mixed(
    SoundDeviceLayer layer, {
    OggOpusCodec? codec,
    Duration longest = MixedSampleOutput.defaultLongest,
  }) => MixedSampleOutput(layer, codec: codec, longest: longest);

  /// The output of a browser: one `AudioContext`, opened and resumed when the
  /// user first touches the page. Null off the web.
  ///
  /// Until then a sample is refused, with nothing in the console. A host that
  /// knows better (an installed app whose sound is always allowed) answers
  /// with [mayStart]. Reads what the browser reads.
  static SampleOutput<Object>? inBrowser({bool Function()? mayStart}) =>
      environment_specific.$openWebSampleOutput(mayStart: mayStart);

  /// The output of iOS and macOS: a player of the system's for each voice,
  /// prepared ahead. A sample is the number its file is open by there.
  ///
  /// It never sets the app's audio session. At rest the arbiter's resting
  /// state is what lets a sample sound; under a holder it sounds in the
  /// holder's session. Reads what the system reads.
  static SampleOutput<int> prepared() => ChannelSampleOutput();

  /// The output of Android: the system's pool for short samples, which holds
  /// them decoded, and a player of its own for each voice of a longer one. A
  /// sample is the number its file is open by there. Reads what the system
  /// reads.
  ///
  /// It asks for no audio focus. [setup] says which volume each use follows and
  /// what the pool takes.
  static SampleOutput<int> pooled({
    AndroidSampleSetup setup = const AndroidSampleSetup(),
  }) => ChannelSampleOutput(
    open: (file) => {
      'file': file,
      'pooledAs': setup.feedback.value,
      'preparedAs': setup.notification.value,
      'streams': setup.streams,
      'largestPooled': setup.largestPooled,
    },
    play: (use) => {'usage': setup.usageOf(use).value},
  );

  /// Decodes a whole sound [file], or answers null when it cannot be read.
  Future<S?> decode(Uint8List file);

  /// Plays [sample] at [volume], from 0 to 1, beside what else sounds. [use]
  /// matters where the platform has a volume for each.
  SampleVoice play(
    S sample, {
    required double volume,
    SampleUse use = SampleUse.feedback,
  });

  /// Gives back what [sample] holds outside of Dart, if anything. It is not
  /// played again; a voice that sounds goes on.
  void release(S sample);

  /// Ends every voice and gives back what it opened. Idempotent.
  Future<void> dispose();
}
