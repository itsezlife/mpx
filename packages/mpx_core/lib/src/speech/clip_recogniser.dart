import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/speech/clip_file.dart';
import 'package:mpx_core/src/speech/speech_download.dart';
import 'package:mpx_core/src/speech/speech_failure.dart';
import 'package:mpx_core/src/speech/spoken_language.dart';
import 'package:mpx_core/src/speech/spoken_text.dart';

/// Writes down what is said in a finished recording. The device stands behind
/// it or a service: one decodes the file it is lent, the other sends it as it
/// is.
///
/// ## Contract
///
/// - Nothing happens before the stream of [hear] is listened to. It has one
///   listener, and lets go of the work when that cancels; nothing comes after.
/// - The last event is [ClipHearing.heard] or [ClipHearing.failed], and then
///   the stream is done. It never gives an error.
/// - A text replaces the one before. One without a word in it is
///   [SpeechFailure.noSpeech], never heard.
/// - The file is opened when its turn comes and released before the last
///   event, and after a cancel.
/// - Work that gives way to something more urgent is [ClipHearing.waiting]
///   again and begins anew.
/// - [refusalOf] is asked often and answers at once.
///
/// `ClipRecogniserContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class ClipRecogniser {
  /// Why [clip] would certainly not be heard, as far as that is known without
  /// trying; null when it is worth a try. A model that can still be fetched is
  /// no reason.
  SpeechFailure? refusalOf(SpokenClip clip);

  /// Tells when an answer of [refusalOf] may have changed.
  Listenable get refusals;

  /// Hears [clip]. In [language] when it is given; otherwise the language is
  /// told from the sound.
  Stream<ClipHearing> hear(SpokenClip clip, {SpokenLanguage? language});
}

/// A finished recording to be heard.
@immutable
final class SpokenClip {
  /// Describes a recording whose file [open] lends.
  const SpokenClip({
    required this.key,
    required this.mimeType,
    required this.open,
    this.duration,
    this.context = const SpeechContext(),
  });

  /// What it is the recording of. Two with equal keys are the same one.
  final Object key;

  /// What its file is, such as `audio/ogg` or `video/mp4`.
  final String mimeType;

  /// How long it is, where that is known before the file is here.
  final Duration? duration;

  /// Lends the file, fetching it first where it is not here. Called once at
  /// most for each hearing; the caller releases the file. Throws when it is not
  /// reached.
  final Future<ClipFile> Function() open;

  /// Words that are likely in it.
  final SpeechContext context;

  @override
  String toString() => 'SpokenClip($mimeType, $duration)';
}

/// What is written around a recording and may be said in it: names above all.
/// It comes from other people, so a recogniser takes only as much as it has a
/// use for.
@immutable
final class SpeechContext {
  /// Creates a context; without arguments there is none.
  const SpeechContext({
    this.title = '',
    this.description = '',
    this.caption = '',
  });

  /// The name of the place it was said in.
  final String title;

  /// What that place says of itself.
  final String description;

  /// What is written under the recording.
  final String caption;

  @override
  bool operator ==(Object other) =>
      other is SpeechContext &&
      other.title == title &&
      other.description == description &&
      other.caption == caption;

  @override
  int get hashCode => Object.hash(title, description, caption);

  @override
  String toString() => 'SpeechContext()';
}

/// Where the hearing of a clip is.
@immutable
sealed class ClipHearing {
  const ClipHearing();

  /// It waits for its turn, or for it again.
  const factory ClipHearing.waiting() = ClipHearing$Waiting;

  /// What [language] needs is being fetched, all of it in [download].
  const factory ClipHearing.downloading(
    SpeechDownload download, {
    SpokenLanguage? language,
  }) = ClipHearing$Downloading;

  /// It is heard; [text] is what is written so far, and empty at first.
  const factory ClipHearing.hearing([SpokenText text]) = ClipHearing$Hearing;

  /// All of it is written down.
  const factory ClipHearing.heard(HeardClip speech) = ClipHearing$Heard;

  /// It was not heard. What was written so far is no longer offered.
  const factory ClipHearing.failed(SpeechFailure reason) = ClipHearing$Failed;
}

/// See [ClipHearing.waiting].
final class ClipHearing$Waiting extends ClipHearing {
  /// Creates the state.
  const ClipHearing$Waiting();

  @override
  bool operator ==(Object other) => other is ClipHearing$Waiting;

  @override
  int get hashCode => (ClipHearing$Waiting).hashCode;

  @override
  String toString() => 'ClipHearing.waiting()';
}

/// See [ClipHearing.downloading].
final class ClipHearing$Downloading extends ClipHearing {
  /// Creates the state.
  const ClipHearing$Downloading(this.download, {this.language});

  /// How far it is.
  final SpeechDownload download;

  /// The language it is fetched for, once one is known.
  final SpokenLanguage? language;

  @override
  bool operator ==(Object other) =>
      other is ClipHearing$Downloading &&
      other.download == download &&
      other.language == language;

  @override
  int get hashCode => Object.hash(ClipHearing$Downloading, download, language);

  @override
  String toString() => 'ClipHearing.downloading($download, $language)';
}

/// See [ClipHearing.hearing].
final class ClipHearing$Hearing extends ClipHearing {
  /// Creates the state.
  const ClipHearing$Hearing([this.text = const SpokenText()]);

  /// What is written so far.
  final SpokenText text;

  @override
  bool operator ==(Object other) =>
      other is ClipHearing$Hearing && other.text == text;

  @override
  int get hashCode => Object.hash(ClipHearing$Hearing, text);

  @override
  String toString() => 'ClipHearing.hearing($text)';
}

/// See [ClipHearing.heard].
final class ClipHearing$Heard extends ClipHearing {
  /// Creates the state.
  const ClipHearing$Heard(this.speech);

  /// What was said.
  final HeardClip speech;

  @override
  bool operator ==(Object other) =>
      other is ClipHearing$Heard && other.speech == speech;

  @override
  int get hashCode => Object.hash(ClipHearing$Heard, speech);

  @override
  String toString() => 'ClipHearing.heard($speech)';
}

/// See [ClipHearing.failed].
final class ClipHearing$Failed extends ClipHearing {
  /// Creates the state.
  const ClipHearing$Failed(this.reason);

  /// Why.
  final SpeechFailure reason;

  @override
  bool operator ==(Object other) =>
      other is ClipHearing$Failed && other.reason == reason;

  @override
  int get hashCode => Object.hash(ClipHearing$Failed, reason);

  @override
  String toString() => 'ClipHearing.failed($reason)';
}

/// What was said in a clip, and who wrote it down: what a host keeps of it.
@immutable
final class HeardClip {
  /// Creates a result.
  const HeardClip({required this.text, required this.writer, this.language});

  /// The text, every word of it committed.
  final SpokenText text;

  /// The language it is in, where the recogniser tells.
  final SpokenLanguage? language;

  /// Who wrote it.
  final SpeechWriter writer;

  @override
  bool operator ==(Object other) =>
      other is HeardClip &&
      other.text == text &&
      other.language == language &&
      other.writer == writer;

  @override
  int get hashCode => Object.hash(text, language, writer);

  @override
  String toString() => 'HeardClip($text, $language, $writer)';
}

/// Where speech is written down.
enum SpeechPlace {
  /// On the device; the sound did not leave it.
  device,

  /// By a service the sound was sent to.
  server,
}

/// Who wrote a text down: a model on the device, or a service.
@immutable
final class SpeechWriter {
  /// Names a writer.
  const SpeechWriter({required this.place, required this.name});

  /// Where it works.
  final SpeechPlace place;

  /// The model with its version, or the service: short, stable and free of
  /// user content, so that a host can tell a text made by an older one.
  final String name;

  @override
  bool operator ==(Object other) =>
      other is SpeechWriter && other.place == place && other.name == name;

  @override
  int get hashCode => Object.hash(place, name);

  @override
  String toString() => 'SpeechWriter(${place.name}, $name)';
}
