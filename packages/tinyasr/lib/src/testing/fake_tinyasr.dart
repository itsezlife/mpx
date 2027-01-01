import 'dart:async';
import 'dart:convert';

import 'package:tinyasr/src/library/tinyasr_event.dart';
import 'package:tinyasr/src/library/tinyasr_exception.dart';
import 'package:tinyasr/src/library/tinyasr_library.dart';
import 'package:tinyasr/src/library/tinyasr_model_data.dart';
import 'package:tinyasr/src/library/tinyasr_word.dart';
import 'package:tinyasr/src/recognizer/tinyasr_engine.dart';
import 'package:tinyasr/src/recognizer/tinyasr_link.dart';
import 'package:tinyasr/src/recognizer/tinyasr_message.dart';
import 'package:tinyasr/src/recognizer/tinyasr_recognizer.dart';
import 'package:tinyasr/src/recognizer/tinyasr_recognizer_client.dart';
import 'package:tinyasr/src/testing/fake_tinyasr_binding.dart';

/// A recogniser with no library and no models, for the tests of what is above
/// it.
///
/// Only the library is made up: the order of the work, the steps, a cancel
/// between two of them and every failure are the real recogniser's. It runs on
/// the test's own thread.
///
/// Any sound says [words], one in each of its seconds, and is in the language
/// [spoken].
final class FakeTinyasr {
  /// Creates the fake. Without [isAvailable] there is no library.
  FakeTinyasr({
    this.words = const ['one', 'two', 'three'],
    List<String> languages = const ['en', 'ru'],
    this.isAvailable = true,
  }) {
    _binding
      ..languages = languages
      ..wordAt = (second) => second < words.length ? words[second] : null;
  }

  final FakeTinyasrBinding _binding = FakeTinyasrBinding();
  Completer<void>? _held;

  /// What is said, a word a second, then silence. Empty for silence alone.
  List<String> words;

  /// Whether there is a library.
  bool isAvailable;

  /// Whether the library that is there starts: without it each recogniser that
  /// is opened fails for this time.
  bool starts = true;

  /// The language an identifier finds; null when nobody speaks.
  String? get spoken => _binding.detectResult == 1 ? _binding.detected : null;
  set spoken(String? language) => _binding
    ..detected = language
    ..detectResult = language == null ? 0 : 1;

  /// How likely [spoken] is, 0 to 1.
  double get probability => _binding.probability;
  set probability(double probability) => _binding.probability = probability;

  /// How likely any sound is in each language an identifier knows, when it is
  /// asked for the shares: what it knows is fixed when it is loaded. `other` is
  /// the rest.
  Map<String, double> get shares => _binding.shares;
  set shares(Map<String, double> shares) => _binding.shares = shares;

  /// How much of any sound is speech to an identifier, 0 to 1.
  double get speechShare => _binding.speechShare;
  set speechShare(double share) => _binding.speechShare = share;

  /// How many recognizers and identifiers are in memory.
  int get loaded => _binding.models.length + _binding.identifiers.length;

  /// How many runs are open.
  int get running => _binding.runs.length;

  /// The recogniser over this library. Each call makes another.
  TinyasrRecognizer recognizer() => TinyasrRecognizerClient(
    hasLibrary: () => isAvailable,
    () async => !starts
        ? throw StateError('it does not start')
        : _Link(
            (tell) => TinyasrEngine(
              open: () async => isAvailable
                  ? TinyasrLibrary.over(_binding)
                  : throw const TinyasrException(
                      TinyasrFault.library,
                      'there is no library',
                    ),
              tell: tell,
              rest: () async {
                await Future<void>.delayed(Duration.zero);
                await _held?.future;
              },
              threads: 1,
              cores: const {},
            ),
          ),
  );

  /// Stops the work after the step that runs, until [resume]: a file that is
  /// being heard stays so, and what is asked meanwhile still comes in.
  void hold() => _held ??= Completer();

  /// Goes on after [hold].
  void resume() {
    _held?.complete();
    _held = null;
  }

  /// The reason the next load or start is refused with, once.
  String? get refusal => _binding.refusal;
  set refusal(String? reason) => _binding.refusal = reason;

  /// The paths of recognizers and paragraph models that never load.
  Set<String> get refusedFiles => _binding.refusedFiles;

  /// What the library was called for, by the names of its functions.
  List<String> get calls => _binding.calls;

  /// The library breaks down at its next work.
  void breakDown() => _binding.breaks = const TinyasrException(
    TinyasrFault.crashed,
    'broken by the test',
  );

  /// Live sound tells [events] at the next step that hears some, in place of
  /// the word it says.
  void tellLive(List<TinyasrTextEvent> events) =>
      _binding.pushes.add(jsonEncode(events.map(_json).toList()));

  static Map<String, Object?> _json(TinyasrTextEvent event) => switch (event) {
    TinyasrCommitted(:final words) => {'type': 'commit', 'words': _all(words)},
    TinyasrProvisional(:final open, :final tail) => {
      'type': 'partial',
      'open': _all(open),
      'tail': _all(tail),
    },
    TinyasrReplaced(:final words) => {'type': 'replace', 'words': _all(words)},
    TinyasrPhraseEnd(:final at, :final probability) => {
      'type': 'eou',
      'at': at.inMilliseconds / 1000,
      'p': probability,
    },
  };

  static List<Map<String, Object?>> _all(List<TinyasrWord> words) => [
    for (final word in words)
      {
        'text': word.text,
        'start': word.start.inMilliseconds / 1000,
        'end': word.end.inMilliseconds / 1000,
        'join': word.isJoined,
      },
  ];
}

/// An engine on the thread of its recogniser. Messages take their form for the
/// way and arrive later, as between isolates.
final class _Link implements TinyasrLink {
  _Link(this._start);

  final TinyasrEngine Function(void Function(TinyasrReply reply) tell) _start;
  late final TinyasrEngine _engine;

  @override
  void listen({
    required void Function(TinyasrReply reply) onReply,
    required void Function(String reason) onLost,
  }) => _engine = _start((reply) {
    final wire = reply.wire;
    Timer.run(() => onReply(TinyasrReply.of(wire)));
  });

  @override
  void send(TinyasrRequest request) {
    final wire = request.wire;
    Timer.run(() => _engine.receive(TinyasrRequest.of(wire)));
  }

  @override
  TinyasrModelData ship(TinyasrModelData model) => model;

  @override
  Future<void> end() async {}
}
