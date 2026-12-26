import 'dart:typed_data';

import 'package:mpx_core/src/audio/ogg_opus_codec.dart';
import 'package:mpx_core/src/recording/record_session.dart';
import 'package:mpx_core/src/recording/record_speech_policy.dart';
import 'package:mpx_core/src/recording/spoken_text.dart';

/// Writes down what is said, while it is said. The host backs it with its
/// recogniser, on the device or on a server.
///
/// ## Contract
///
/// - The sound is one channel at [OggOpusCodec.sampleRate], each sample -1 to
///   1, in blocks of any length. It may stand still for as long as a recording
///   is paused, and the first blocks may come faster than they were said.
/// - Each text is the whole of it so far and replaces the one before, timed
///   from the first sample.
/// - Once the sound is done the last words come and the stream is done.
/// - A listener that cancels lets the recogniser go; nothing comes after.
/// - A recogniser that fails gives an error and is done.
///
/// `RecordRecogniserContract` (in `testing.dart`) holds every implementation
/// to this.
abstract interface class RecordRecogniser {
  /// Begins to listen to [sound], for [ownerKey]. The stream has one listener.
  Stream<SpokenText> recognise(Object ownerKey, Stream<Float32List> sound);
}

/// Where the text of a dictation goes.
///
/// ## Contract
///
/// - [keep] puts the text where the owner writes, also when the owner is not
///   on screen.
/// - [send] completes once the text is the host's: true when it was taken,
///   false when it stays with the session. It does not wait for the network.
///
/// `RecordTextSinkContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class RecordTextSink {
  /// Puts [text] into the field of [ownerKey].
  void keep(Object ownerKey, String text);

  /// Sends [text] as a message of its own.
  Future<bool> send(Object ownerKey, String text);
}

/// Whether speech can be written down for an owner now, as the host answers
/// it: whether text may be sent there, a language is known, a model is ready.
enum RecordSpeechAccess {
  /// It cannot.
  none,

  /// It can, and a voice may be recorded too.
  besideVoice,

  /// It can, and a voice may not be recorded.
  insteadOfVoice,
}

/// What a control offers of dictation; [RecordSession.dictationFor].
enum RecordDictationOffer {
  /// Nothing.
  none,

  /// A slide of the held voice recording turns it into a dictation.
  slide,

  /// The button dictates in place of recording a voice.
  hold,
}

/// The host's part in dictation and in the live transcript of a voice. A
/// session without one has neither, whatever its [RecordSpeechPolicy] says.
final class RecordSpeech {
  /// Binds the parts.
  const RecordSpeech({
    required this.recogniser,
    required this.sink,
    this.accessFor = _besideVoice,
    this.wantsTranscript = _always,
  });

  /// Who writes down.
  final RecordRecogniser recogniser;

  /// Where the text goes.
  final RecordTextSink sink;

  /// Whether speech can be written down for an owner now.
  final RecordSpeechAccess Function(Object ownerKey) accessFor;

  /// The user's setting for the live transcript; it counts only where the
  /// policy has one.
  final bool Function() wantsTranscript;

  /// What [policy] offers of dictation for [ownerKey].
  RecordDictationOffer offerFor(Object ownerKey, RecordSpeechPolicy policy) =>
      switch (accessFor(ownerKey)) {
        RecordSpeechAccess.insteadOfVoice when policy.holdsInsteadOfVoice =>
          RecordDictationOffer.hold,
        // With the transcript there is a text already.
        RecordSpeechAccess.besideVoice
            when policy.slides && !_transcribes(policy) =>
          RecordDictationOffer.slide,
        _ => RecordDictationOffer.none,
      };

  /// Whether [policy] has a voice of [ownerKey] written down as it is
  /// recorded.
  bool transcribesFor(Object ownerKey, RecordSpeechPolicy policy) =>
      _transcribes(policy) &&
      accessFor(ownerKey) == RecordSpeechAccess.besideVoice;

  bool _transcribes(RecordSpeechPolicy policy) =>
      policy.transcribesVoice && wantsTranscript();

  static RecordSpeechAccess _besideVoice(Object ownerKey) =>
      RecordSpeechAccess.besideVoice;

  static bool _always() => true;
}
