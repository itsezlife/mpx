import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/audio/ogg_opus_codec.dart';
import 'package:mpx_core/src/speech/live_speech.dart';
import 'package:mpx_core/src/speech/spoken_language.dart';

/// Writes down what is said, while it is said. The host backs it with its
/// recogniser, on the device or on a server.
///
/// `RecordRecogniserContract` (in `testing.dart`) holds every implementation
/// to the contract of a [RecordListening].
abstract interface class RecordRecogniser {
  /// Gets ready to listen for [ownerKey], who is likely to speak one of
  /// [languages], likeliest first; empty when nobody can say. Called when a
  /// recording starts, long before anyone may ask for its text.
  ///
  /// One whose sound is over may still be writing when the next begins: each
  /// gets its text, whoever is first.
  RecordListening listen(
    Object ownerKey, {
    List<SpokenLanguage> languages = const [],
  });
}

/// One sound being written down.
///
/// ## Contract
///
/// - The sound is one channel at [OggOpusCodec.sampleRate], each sample -1 to
///   1, in blocks of any length. They may come faster than they were said. A
///   block is not changed after it was given, by either side.
/// - Until [begin] the sound is only kept ([LiveSpeechStage.kept]): nothing is
///   recognised or fetched, and no sound leaves the device. What is on the
///   device may be loaded ahead. Whoever gives the sound limits how much there
///   is before [begin]; the recogniser keeps it in as little memory as it can.
/// - From [begin] on the text starts where the sound does. [speech] has the
///   whole of it, timed from the first sample.
/// - A committed word stays as it is, and so do the words before it. Only a
///   change of the language writes everything anew.
/// - What is missing is waited for, and no sound is lost meanwhile: a model
///   that arrives after [end] still hears all of it.
/// - A model that is not fetched without being asked for is waited for in
///   [LiveSpeechStage.needsModel], until [pickLanguage] asks for it. After [end]
///   nobody can: the recogniser fails with `SpeechFailure.noModel`.
/// - After [pause] what was said is written to its end and committed. The next
///   block goes on after it.
/// - After [end] the last words come, and then [LiveSpeechStage.done].
/// - A recogniser that fails says so in the stage and nowhere else. Its text
///   stays, all of it committed.
/// - Once the stage is over, or after [letGo], nothing changes any more.
/// - No method throws, and none does anything twice. In a stage that does not
///   take it, it is ignored.
abstract interface class RecordListening {
  /// What is written down so far, and what the recogniser does.
  ValueListenable<LiveSpeech> get speech;

  /// Gives the next [block] of sound.
  void hear(Float32List block);

  /// Asks for the text. Once.
  void begin();

  /// The speaker paused.
  void pause();

  /// Writes down in [language] alone, whatever was heard, and everything
  /// again from the first sample, as far as it is still kept. Its model is
  /// fetched on any network: a person asked. Null goes back to telling the
  /// language from the sound.
  void pickLanguage(SpokenLanguage? language);

  /// The sound is over; the last words may still come.
  void end();

  /// Lets the recogniser go at once.
  void letGo();
}
