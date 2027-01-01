import 'dart:async';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:tinyasr/src/library/tinyasr_arguments.dart';
import 'package:tinyasr/src/library/tinyasr_availability.dart';
import 'package:tinyasr/src/library/tinyasr_context.dart';
import 'package:tinyasr/src/library/tinyasr_event.dart';
import 'package:tinyasr/src/library/tinyasr_exception.dart';
import 'package:tinyasr/src/library/tinyasr_model_data.dart';
import 'package:tinyasr/src/recognizer/tinyasr_link_vm.dart'
    if (dart.library.js_interop) 'package:tinyasr/src/recognizer/tinyasr_link_js.dart';
import 'package:tinyasr/src/recognizer/tinyasr_recognizer_client.dart';
import 'package:tinyasr/src/web/tinyasr_web_files.dart';

/// Speech recognition off the calling thread: an isolate, in a page a worker,
/// that owns the library, its models and the runs on them.
///
/// It works on one thing at a time, in short steps, and between two of them it
/// looks at what was asked meanwhile:
///
/// - **Live runs come first**, each new piece of sound as it arrives.
/// - **File runs go one after another**, in the order they were started, in the
///   time live runs leave. A step hears about a second of sound, and a sentence
///   once it is complete.
/// - [TinyasrRun.cancel] and a load wait for the step that runs, no longer.
///
/// It starts at the first call and lives until [close]. What the library cannot
/// survive ends a native process; where it does not, every run and call fails
/// with [TinyasrFault.crashed], and only a new recogniser helps.
abstract interface class TinyasrRecognizer {
  /// Creates a recogniser whose models work on [threads] threads.
  ///
  /// [cores] are the processor's cores they are held to, by number
  /// (`TinyasrCpu`); none leaves the choice to the system. [web] is where a
  /// page finds the files.
  factory TinyasrRecognizer({
    int threads = 1,
    Set<int> cores = const {},
    TinyasrWebFiles web = const TinyasrWebFiles(),
  }) {
    // Here, where the mistake is, and not in the isolate.
    TinyasrArguments.threads(threads);
    TinyasrArguments.cores(cores);
    return TinyasrRecognizerClient(
      () => $startLink(threads: threads, cores: cores, web: web),
    );
  }

  /// Whether there is a library, which this opens. Never fails: without one
  /// this is where a caller learns of it, and every other call fails. Where
  /// [TinyasrUnavailable.mayOpenLater], another recogniser may have it.
  Future<TinyasrAvailability> availability();

  /// Loads a [recognizer] (`.tzf`) with the [voiceDetector]
  /// (`silero_vad.onnx`) it cannot do without, and a [paragraphs] model
  /// (`tinypar.tpar`) if the text should have lines.
  ///
  /// Give files where there are any: bytes are copied on the calling thread. A
  /// page gives the `blob:` address of a `Blob` as a file, and the worker reads
  /// it.
  ///
  /// Fails with a [TinyasrException] that names the file it refused.
  Future<TinyasrLoadedModels> loadModels({
    required TinyasrModelData recognizer,
    required TinyasrModelData voiceDetector,
    TinyasrModelData? paragraphs,
  });

  /// Loads a language identifier (`tinylid.bin`) with the [voiceDetector] that
  /// finds the speech for it.
  Future<TinyasrLoadedIdentifier> loadIdentifier({
    required TinyasrModelData model,
    required TinyasrModelData voiceDetector,
  });

  /// Cancels what runs, releases every model and ends the isolate; completes
  /// when that is done. The system's allocator may keep the freed memory with
  /// the process for a while. Every call after it is a [StateError].
  Future<void> close();
}

/// Models in the memory of a recogniser.
abstract interface class TinyasrLoadedModels {
  /// The codes of the languages it hears. A run takes one of them.
  List<String> get languages;

  /// How much live sound it takes in at a time: words show this much after they
  /// were said at the earliest.
  Duration get chunk;

  /// Starts to hear live sound in [language].
  ///
  /// [beam] is how many readings a pass over a whole sentence weighs: 0 for the
  /// library's default (4), 1 for the fastest. [lowCpu] saves work on a slow
  /// device. [context] is what it is about.
  ///
  /// Short sound that begins with a word may lose it: a quarter of a second of
  /// silence before it helps.
  TinyasrLiveRun startLive({
    required String language,
    int beam = 0,
    bool lowCpu = false,
    TinyasrContext? context,
  });

  /// Starts on a recording in [language], after the file runs before it. The
  /// other parameters are as for [startLive].
  ///
  /// [sound] is its samples (one channel, 16000 a second, -1 to 1) in chunks of
  /// any length, some seconds being best. It is listened to when its turn comes
  /// and paused while two chunks wait, so a decoder behind it works only as
  /// fast as the sound is heard.
  TinyasrRun startFile({
    required String language,
    required Stream<Float32List> sound,
    int beam = 0,
    TinyasrContext? context,
  });

  /// Cancels the runs on these models and releases them; completes when that is
  /// done. A second call does nothing.
  Future<void> unload();
}

/// One recognition, live or of a recording.
abstract interface class TinyasrRun {
  /// What it tells, for one listener. It ends with [TinyasrDone] or
  /// [TinyasrFailed]; after [cancel] it closes without either.
  Stream<TinyasrEvent> get events;

  /// Ends it where it is. Completes when the recogniser has let go of it, so
  /// that the next one starts at once: at most a step later. Nothing is told
  /// after the call. For a run that is over it does nothing.
  Future<void> cancel();
}

/// The recognition of sound as it comes.
abstract interface class TinyasrLiveRun implements TinyasrRun {
  /// Adds [samples] (one channel, 16000 a second, -1 to 1), which are copied.
  /// Sound that comes faster than it is heard waits; [TinyasrProgress] tells
  /// how far the recogniser is.
  ///
  /// Ignored when the run is over. A [StateError] after [finish].
  void add(Float32List samples);

  /// Ends the sound: what waits is heard, and every open word becomes final.
  void finish();
}

/// A language identifier in the memory of a recogniser.
abstract interface class TinyasrLoadedIdentifier {
  /// Which language is spoken in [samples] (one channel, 16000 a second, -1 to
  /// 1), of [candidates] or of all it knows.
  ///
  /// Candidates are codes as the models name them, and the answer is one of
  /// them. It runs as one step, after the step that runs, and its time grows
  /// with the sound: half a minute is enough.
  Future<TinyasrSpokenLanguage> identify(
    Float32List samples, {
    List<String>? candidates,
  });

  /// How likely [speech] (one channel, 16000 a second, -1 to 1) is in each
  /// language it knows, by the code; `other` stands for the rest.
  ///
  /// It hears the first 30 seconds as they are, pauses and noise too: give it
  /// the speech alone. With [candidates] a language outside them gives its share
  /// to the closest one among them, else to `other`. It runs as [identify]
  /// does.
  Future<Map<String, double>> sharesOf(
    Float32List speech, {
    List<String>? candidates,
  });

  /// Releases it. A second call does nothing.
  Future<void> unload();
}

/// The answer of [TinyasrLoadedIdentifier.identify].
@immutable
final class TinyasrSpokenLanguage {
  /// Creates the answer.
  const TinyasrSpokenLanguage({
    required this.language,
    required this.probability,
    required this.speech,
  });

  /// The code of the likeliest language, null when nobody speaks.
  final String? language;

  /// How likely it is among the candidates, 0 to 1.
  final double probability;

  /// How much of the sound is speech: an answer from little of it is a guess.
  final Duration speech;

  @override
  bool operator ==(Object other) =>
      other is TinyasrSpokenLanguage &&
      other.language == language &&
      other.probability == probability &&
      other.speech == speech;

  @override
  int get hashCode => Object.hash(language, probability, speech);

  @override
  String toString() =>
      'TinyasrSpokenLanguage($language, $probability, speech: $speech)';
}
