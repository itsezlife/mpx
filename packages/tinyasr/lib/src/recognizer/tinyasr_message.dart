import 'dart:typed_data';

import 'package:tinyasr/src/library/tinyasr_context.dart';
import 'package:tinyasr/src/library/tinyasr_event.dart';
import 'package:tinyasr/src/library/tinyasr_exception.dart';
import 'package:tinyasr/src/library/tinyasr_model_data.dart';
import 'package:tinyasr/src/library/tinyasr_word.dart';

/// A message between a recogniser and its engine as it crosses: a name, then
/// numbers, texts, booleans, nulls, lists of these, and sound or bytes. A page
/// can send no more than that to a worker.
///
/// Sound and bytes stand only at the top level, where a link finds them to hand
/// them over without a copy.
typedef TinyasrWire = List<Object?>;

/// What a recogniser asks of its engine.
///
/// Numbers name what was made: a call by its answer, a run, and the models or
/// the identifier by the call that loaded them.
sealed class TinyasrRequest {
  const TinyasrRequest();

  /// Reads what [wire] gave.
  factory TinyasrRequest.of(TinyasrWire wire) => switch (wire) {
    ['open', final int id] => TinyasrOpen(id),
    [
      'load',
      final int id,
      final Object? recognizerKind,
      final Object? recognizer,
      final Object? voiceDetectorKind,
      final Object? voiceDetector,
      final Object? paragraphsKind,
      final Object? paragraphs,
    ] =>
      TinyasrLoad(
        id,
        recognizer: _model(recognizerKind, recognizer)!,
        voiceDetector: _model(voiceDetectorKind, voiceDetector)!,
        paragraphs: _model(paragraphsKind, paragraphs),
      ),
    [
      'loadIdentifier',
      final int id,
      final Object? modelKind,
      final Object? model,
      final Object? voiceDetectorKind,
      final Object? voiceDetector,
    ] =>
      TinyasrLoadIdentifier(
        id,
        model: _model(modelKind, model)!,
        voiceDetector: _model(voiceDetectorKind, voiceDetector)!,
      ),
    ['unload', final int id, final int loaded] => TinyasrUnload(id, loaded),
    [
      'start',
      final int run,
      final int models,
      final bool isLive,
      final String language,
      final int beam,
      final bool lowCpu,
      final List<Object?>? context,
    ] =>
      TinyasrStart(
        run,
        models: models,
        isLive: isLive,
        language: language,
        beam: beam,
        lowCpu: lowCpu,
        context: context == null
            ? null
            : TinyasrContext(
                title: context[0] as String?,
                caption: context[1] as String?,
                description: context[2] as String?,
                score: (context[3] as num?)?.toDouble(),
              ),
      ),
    ['add', final int run, final Float32List samples] => TinyasrAdd(
      run,
      samples,
    ),
    ['finish', final int run] => TinyasrFinish(run),
    ['cancel', final int run] => TinyasrCancel(run),
    [
      'identify',
      final int id,
      final int identifier,
      final Float32List samples,
      final List<Object?>? candidates,
    ] =>
      TinyasrIdentify(
        id,
        identifier: identifier,
        samples: samples,
        candidates: candidates?.cast(),
      ),
    [
      'share',
      final int id,
      final int identifier,
      final Float32List speech,
      final List<Object?>? candidates,
    ] =>
      TinyasrShare(
        id,
        identifier: identifier,
        speech: speech,
        candidates: candidates?.cast(),
      ),
    ['close', final int id] => TinyasrClose(id),
    _ => throw FormatException('not a request: ${wire.firstOrNull}'),
  };

  /// This as it crosses.
  TinyasrWire get wire;

  static List<Object?> _wireOf(TinyasrModelData? model) => switch (model) {
    null => const [null, null],
    TinyasrModelFile(:final path) => ['file', path],
    TinyasrModelBytes(:final bytes) => ['bytes', bytes],
    TinyasrModelMemory(:final address, :final size) => [
      'memory',
      [address, size],
    ],
  };

  static TinyasrModelData? _model(Object? kind, Object? value) =>
      switch ((kind, value)) {
        (null, _) => null,
        ('file', final String path) => TinyasrModelFile(path),
        ('bytes', final Uint8List bytes) => TinyasrModelBytes(bytes),
        ('memory', [final int address, final int size]) => TinyasrModelMemory(
          address,
          size,
        ),
        _ => throw FormatException('not a model: $kind'),
      };
}

/// Opens the library: answered with [TinyasrOpened].
final class TinyasrOpen extends TinyasrRequest {
  /// Creates the request.
  const TinyasrOpen(this.id);

  /// The call.
  final int id;

  @override
  TinyasrWire get wire => ['open', id];
}

/// Loads models: answered with [TinyasrLoaded].
final class TinyasrLoad extends TinyasrRequest {
  /// Creates the request.
  const TinyasrLoad(
    this.id, {
    required this.recognizer,
    required this.voiceDetector,
    required this.paragraphs,
  });

  /// The call, and from then on the models.
  final int id;

  /// The recognizer's file.
  final TinyasrModelData recognizer;

  /// The voice detector's file.
  final TinyasrModelData voiceDetector;

  /// The paragraph model's file.
  final TinyasrModelData? paragraphs;

  @override
  TinyasrWire get wire => [
    'load',
    id,
    ...TinyasrRequest._wireOf(recognizer),
    ...TinyasrRequest._wireOf(voiceDetector),
    ...TinyasrRequest._wireOf(paragraphs),
  ];
}

/// Loads an identifier: answered with [TinyasrLoaded].
final class TinyasrLoadIdentifier extends TinyasrRequest {
  /// Creates the request.
  const TinyasrLoadIdentifier(
    this.id, {
    required this.model,
    required this.voiceDetector,
  });

  /// The call, and from then on the identifier.
  final int id;

  /// The identifier's file.
  final TinyasrModelData model;

  /// The voice detector's file.
  final TinyasrModelData voiceDetector;

  @override
  TinyasrWire get wire => [
    'loadIdentifier',
    id,
    ...TinyasrRequest._wireOf(model),
    ...TinyasrRequest._wireOf(voiceDetector),
  ];
}

/// Releases models or an identifier: answered with [TinyasrAnswered].
final class TinyasrUnload extends TinyasrRequest {
  /// Creates the request.
  const TinyasrUnload(this.id, this.loaded);

  /// The call.
  final int id;

  /// What goes.
  final int loaded;

  @override
  TinyasrWire get wire => ['unload', id, loaded];
}

/// Starts a run: answered with its events and [TinyasrEnded].
final class TinyasrStart extends TinyasrRequest {
  /// Creates the request.
  const TinyasrStart(
    this.run, {
    required this.models,
    required this.isLive,
    required this.language,
    required this.beam,
    required this.lowCpu,
    required this.context,
  });

  /// The run.
  final int run;

  /// What it works on.
  final int models;

  /// Live sound, or a recording.
  final bool isLive;

  /// See `TinyasrLoadedModels.startLive`.
  final String language;

  /// See `TinyasrLoadedModels.startLive`.
  final int beam;

  /// See `TinyasrLoadedModels.startLive`.
  final bool lowCpu;

  /// See `TinyasrLoadedModels.startLive`.
  final TinyasrContext? context;

  @override
  TinyasrWire get wire => [
    'start',
    run,
    models,
    isLive,
    language,
    beam,
    lowCpu,
    switch (context) {
      null => null,
      TinyasrContext(
        :final title,
        :final caption,
        :final description,
        :final score,
      ) =>
        [title, caption, description, score],
    },
  ];
}

/// Adds sound to a run.
final class TinyasrAdd extends TinyasrRequest {
  /// Creates the request.
  const TinyasrAdd(this.run, this.samples);

  /// The run.
  final int run;

  /// The sound.
  final Float32List samples;

  @override
  TinyasrWire get wire => ['add', run, samples];
}

/// Ends the sound of a run.
final class TinyasrFinish extends TinyasrRequest {
  /// Creates the request.
  const TinyasrFinish(this.run);

  /// The run.
  final int run;

  @override
  TinyasrWire get wire => ['finish', run];
}

/// Ends a run: answered with [TinyasrEnded], unless it has ended already.
final class TinyasrCancel extends TinyasrRequest {
  /// Creates the request.
  const TinyasrCancel(this.run);

  /// The run.
  final int run;

  @override
  TinyasrWire get wire => ['cancel', run];
}

/// Asks for the language: answered with [TinyasrIdentified].
final class TinyasrIdentify extends TinyasrRequest {
  /// Creates the request.
  const TinyasrIdentify(
    this.id, {
    required this.identifier,
    required this.samples,
    required this.candidates,
  });

  /// The call.
  final int id;

  /// Who identifies.
  final int identifier;

  /// The sound.
  final Float32List samples;

  /// The languages in question.
  final List<String>? candidates;

  @override
  TinyasrWire get wire => ['identify', id, identifier, samples, candidates];
}

/// Asks for the share of each language: answered with [TinyasrShared].
final class TinyasrShare extends TinyasrRequest {
  /// Creates the request.
  const TinyasrShare(
    this.id, {
    required this.identifier,
    required this.speech,
    required this.candidates,
  });

  /// The call.
  final int id;

  /// Who identifies.
  final int identifier;

  /// The sound, of speech alone.
  final Float32List speech;

  /// The languages in question.
  final List<String>? candidates;

  @override
  TinyasrWire get wire => ['share', id, identifier, speech, candidates];
}

/// Releases everything: answered with [TinyasrAnswered], the last message.
final class TinyasrClose extends TinyasrRequest {
  /// Creates the request.
  const TinyasrClose(this.id);

  /// The call.
  final int id;

  @override
  TinyasrWire get wire => ['close', id];
}

/// What an engine tells its recogniser.
sealed class TinyasrReply {
  const TinyasrReply();

  /// Reads what [wire] gave.
  factory TinyasrReply.of(TinyasrWire wire) => switch (wire) {
    ['opened', final int id, final int version, final String? because] =>
      TinyasrOpened(id, version: version, oneThreadBecause: because),
    ['loaded', final int id, final List<Object?> languages, final int chunk] =>
      TinyasrLoaded(
        id,
        languages: languages.cast(),
        chunk: Duration(milliseconds: chunk),
      ),
    ['answered', final int id] => TinyasrAnswered(id),
    [
      'identified',
      final int id,
      final String? language,
      final num probability,
      final int speech,
    ] =>
      TinyasrIdentified(
        id,
        language: language,
        probability: probability.toDouble(),
        speech: Duration(milliseconds: speech),
      ),
    [
      'shared',
      final int id,
      final List<Object?> languages,
      final List<Object?> shares,
    ] =>
      TinyasrShared(
        id,
        shares: Map.fromIterables(
          languages.cast(),
          shares.cast<num>().map((share) => share.toDouble()),
        ),
      ),
    ['failed', final int id, final String fault, final String message] =>
      TinyasrCallFailed(
        id,
        TinyasrException(TinyasrFault.values.byName(fault), message),
      ),
    ['told', final int run, ...final event] => TinyasrTold(run, _event(event)),
    ['heard', final int run] => TinyasrHeard(run),
    ['ended', final int run] => TinyasrEnded(run),
    _ => throw FormatException('not a reply: ${wire.firstOrNull}'),
  };

  /// This as it crosses.
  TinyasrWire get wire;

  static List<Object?> _wireOf(TinyasrEvent event) => switch (event) {
    TinyasrCommitted(:final words) => ['committed', _words(words)],
    TinyasrProvisional(:final open, :final tail) => [
      'provisional',
      _words(open),
      _words(tail),
    ],
    TinyasrReplaced(:final words) => ['replaced', _words(words)],
    TinyasrPhraseEnd(:final at, :final probability) => [
      'phraseEnd',
      at.inMilliseconds,
      probability,
    ],
    TinyasrProgress(:final position) => ['progress', position.inMilliseconds],
    TinyasrDone() => const ['done'],
    TinyasrFailed(:final reason) => [
      'failed',
      reason.fault.name,
      reason.message,
    ],
  };

  static TinyasrEvent _event(List<Object?> wire) => switch (wire) {
    ['committed', final List<Object?> words] => TinyasrCommitted(_read(words)),
    ['provisional', final List<Object?> open, final List<Object?> tail] =>
      TinyasrProvisional(open: _read(open), tail: _read(tail)),
    ['replaced', final List<Object?> words] => TinyasrReplaced(_read(words)),
    ['phraseEnd', final int at, final num probability] => TinyasrPhraseEnd(
      at: Duration(milliseconds: at),
      probability: probability.toDouble(),
    ),
    ['progress', final int position] => TinyasrProgress(
      Duration(milliseconds: position),
    ),
    ['done'] => const TinyasrDone(),
    ['failed', final String fault, final String message] => TinyasrFailed(
      TinyasrException(TinyasrFault.values.byName(fault), message),
    ),
    _ => throw FormatException('not an event: ${wire.firstOrNull}'),
  };

  // Four in a row for each word.
  static List<Object?> _words(List<TinyasrWord> words) => [
    for (final word in words) ...[
      word.text,
      word.start.inMilliseconds,
      word.end.inMilliseconds,
      word.isJoined,
    ],
  ];

  static List<TinyasrWord> _read(List<Object?> wire) => [
    for (var at = 0; at < wire.length; at += 4)
      TinyasrWord(
        wire[at]! as String,
        start: Duration(milliseconds: wire[at + 1]! as int),
        end: Duration(milliseconds: wire[at + 2]! as int),
        isJoined: wire[at + 3]! as bool,
      ),
  ];
}

/// The library is there.
final class TinyasrOpened extends TinyasrReply {
  /// Creates the reply.
  const TinyasrOpened(
    this.id, {
    required this.version,
    required this.oneThreadBecause,
  });

  /// The call.
  final int id;

  /// See `TinyasrLibrary.version`.
  final int version;

  /// See `TinyasrLibrary.oneThreadBecause`.
  final String? oneThreadBecause;

  @override
  TinyasrWire get wire => ['opened', id, version, oneThreadBecause];
}

/// Models or an identifier are in memory.
final class TinyasrLoaded extends TinyasrReply {
  /// Creates the reply.
  const TinyasrLoaded(this.id, {required this.languages, required this.chunk});

  /// The call, which names them.
  final int id;

  /// What the models hear.
  final List<String> languages;

  /// See `TinyasrLoadedModels.chunk`.
  final Duration chunk;

  @override
  TinyasrWire get wire => ['loaded', id, languages, chunk.inMilliseconds];
}

/// A call is done.
final class TinyasrAnswered extends TinyasrReply {
  /// Creates the reply.
  const TinyasrAnswered(this.id);

  /// The call.
  final int id;

  @override
  TinyasrWire get wire => ['answered', id];
}

/// The language.
final class TinyasrIdentified extends TinyasrReply {
  /// Creates the reply.
  const TinyasrIdentified(
    this.id, {
    required this.language,
    required this.probability,
    required this.speech,
  });

  /// The call.
  final int id;

  /// See `TinyasrSpokenLanguage`.
  final String? language;

  /// See `TinyasrSpokenLanguage`.
  final double probability;

  /// See `TinyasrSpokenLanguage`.
  final Duration speech;

  @override
  TinyasrWire get wire => [
    'identified',
    id,
    language,
    probability,
    speech.inMilliseconds,
  ];
}

/// The share of each language.
final class TinyasrShared extends TinyasrReply {
  /// Creates the reply.
  const TinyasrShared(this.id, {required this.shares});

  /// The call.
  final int id;

  /// By the code of the language.
  final Map<String, double> shares;

  @override
  TinyasrWire get wire => [
    'shared',
    id,
    shares.keys.toList(),
    shares.values.toList(),
  ];
}

/// A call failed.
final class TinyasrCallFailed extends TinyasrReply {
  /// Creates the reply.
  const TinyasrCallFailed(this.id, this.reason);

  /// The call.
  final int id;

  /// Why.
  final TinyasrException reason;

  @override
  TinyasrWire get wire => ['failed', id, reason.fault.name, reason.message];
}

/// A run tells something.
final class TinyasrTold extends TinyasrReply {
  /// Creates the reply.
  const TinyasrTold(this.run, this.event);

  /// The run.
  final int run;

  /// What it tells.
  final TinyasrEvent event;

  @override
  TinyasrWire get wire => ['told', run, ...TinyasrReply._wireOf(event)];
}

/// A file run took in one chunk of its sound, or with its turn asks for the
/// first.
final class TinyasrHeard extends TinyasrReply {
  /// Creates the reply.
  const TinyasrHeard(this.run);

  /// The run.
  final int run;

  @override
  TinyasrWire get wire => ['heard', run];
}

/// A run is released.
final class TinyasrEnded extends TinyasrReply {
  /// Creates the reply.
  const TinyasrEnded(this.run);

  /// The run.
  final int run;

  @override
  TinyasrWire get wire => ['ended', run];
}
