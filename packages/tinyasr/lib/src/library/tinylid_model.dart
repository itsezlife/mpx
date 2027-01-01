import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:tinyasr/src/binding/tinyasr_binding.dart';
import 'package:tinyasr/src/library/tinyasr_arguments.dart';
import 'package:tinyasr/src/library/tinyasr_exception.dart';
import 'package:tinyasr/src/library/tinyasr_model_data.dart';
import 'package:tinyasr/src/library/tinyasr_models.dart';

/// A loaded language identifier: it says which language is spoken, and only
/// that. A recognizer takes one language and never guesses it.
final class TinylidModel {
  TinylidModel._(this._binding, this._address, this._melBands) {
    _dropped.attach(this, (_binding, _address), detach: this);
  }

  /// See `TinyasrLibrary.loadIdentifier`.
  @internal
  factory TinylidModel.load(TinyasrBinding binding, TinyasrModelData model) =>
      binding.usingModel(model, TinyasrFault.identifier, (address, size) {
        // The call gives no reason.
        final identifier = size == 0 ? 0 : binding.lidLoad(address, size);
        if (identifier == 0) {
          throw const TinyasrException(
            TinyasrFault.identifier,
            'not a language identifier this library reads',
          );
        }
        // No function tells it, and `log_mel` writes as many as the file says
        // whatever the header promises. The third number of the file.
        final melBands = ByteData.sublistView(
          binding.read(address + 8, 4),
        ).getUint32(0, Endian.little);
        return TinylidModel._(binding, identifier, melBands);
      });

  static final Finalizer<(TinyasrBinding, int)> _dropped = Finalizer(
    (model) => model.$1.lidFree(model.$2),
  );

  /// The rate the calls without a rate take, samples a second.
  static const sampleRate = 16000;

  /// Times of [logMel]: 30 seconds.
  static const _melFrames = 3000;

  final TinyasrBinding _binding;
  final int _address;
  final int _melBands;
  bool _isClosed = false;
  bool _hasVoiceDetector = false;

  int get _open =>
      _isClosed ? throw StateError('The identifier is closed.') : _address;

  /// What it tells apart, in the order of [predict]'s numbers: codes of
  /// languages, and `other`.
  late final List<String> languages = List.unmodifiable([
    for (var i = 0; i < _binding.lidLanguageCount(_open); i++)
      _binding.text(_binding.lidLanguage(_open, i))!,
  ]);

  /// Whether [setVoiceDetector] was called.
  bool get hasVoiceDetector => _hasVoiceDetector;

  /// Gives it the voice detector (`silero_vad.onnx`), so that [detect] hears
  /// only the speech. [speech] needs it.
  void setVoiceDetector(TinyasrModelData voiceDetector) {
    final model = _open;
    final result = _binding.usingModel(
      voiceDetector,
      TinyasrFault.voiceDetector,
      (address, size) => _binding.lidSetVad(model, address, size),
    );
    if (result != 0) {
      throw const TinyasrException(
        TinyasrFault.voiceDetector,
        'not a voice detector this library reads',
      );
    }
    _hasVoiceDetector = true;
  }

  /// Sets how many threads [detect] and a parallel [predict] work on, as
  /// `TinyasrModels.setThreads`.
  void setThreads(int threads) =>
      _binding.lidSetThreads(_open, TinyasrArguments.threads(threads));

  /// Which of [candidates] is spoken in [samples] (one channel, 16000 a
  /// second), and how likely among them; null when there is no speech or it
  /// knows none of them. Every language it knows when null.
  ///
  /// It always names one, with a low probability when the speech is in none.
  /// Of several spellings of one language it names the first, so list the one
  /// to be written. It hears the first 30 seconds of speech.
  ({String language, double probability})? detect(
    Float32List samples, {
    List<String>? candidates,
  }) {
    final model = _open;
    TinyasrArguments.samples(samples);
    final codes = TinyasrArguments.codes(candidates, 'candidates');
    // It names one of the candidates or of its own.
    final names = [...?candidates, ...languages];
    final size =
        1 +
        names.map((code) => utf8.encode(code).length).fold<int>(0, math.max);
    return _binding.usingSamples(
      samples,
      (address) => _binding.usingText(
        codes,
        (codes) => _binding.using(
          size,
          (language) => _binding.using(4, (probability) {
            final found = _binding.lidDetect(
              model,
              address,
              samples.length,
              codes,
              language,
              size,
              probability,
            );
            return switch (found) {
              1 => (
                language: _binding.text(language)!,
                probability: _binding.samples(probability, 1).single,
              ),
              0 => null,
              _ => throw const TinyasrException(
                TinyasrFault.identifier,
                'the identifier refused the sound',
              ),
            };
          }),
        ),
      ),
    );
  }

  /// How likely [samples] are in each of [languages]. It hears the first 30
  /// seconds, silence and noise too: give it [speech].
  ///
  /// [exact] is a little surer and takes the time of 30 seconds for any length.
  /// [parallel] uses the threads of [setThreads].
  Float32List predict(
    Float32List samples, {
    int sampleRate = TinylidModel.sampleRate,
    bool exact = false,
    bool parallel = false,
  }) {
    final model = _open;
    TinyasrArguments.samples(samples);
    _checkRate(sampleRate);
    return _filled(
      languages.length,
      samples,
      (address, out) => _binding.lidPredict(
        model,
        address,
        samples.length,
        sampleRate,
        exact ? 1 : 0,
        out,
        parallel: parallel,
      ),
    );
  }

  /// [probabilities] of [predict] over [languages] alone: a language outside
  /// them gives its share to the closest one among them, else to `other`.
  Float32List restrict(Float32List probabilities, List<String> languages) {
    final model = _open;
    if (probabilities.length != this.languages.length) {
      throw ArgumentError.value(
        probabilities.length,
        'probabilities',
        'not one for each of the ${this.languages.length} languages',
      );
    }
    TinyasrArguments.samples(probabilities);
    final codes = TinyasrArguments.codes(languages, 'languages');
    return _filled(
      probabilities.length,
      probabilities,
      (address, out) => _binding.usingText(
        codes,
        (codes) => _binding.lidRestrict(model, address, codes, out),
      ),
    );
  }

  /// Only the speech of [samples] (one channel, 16000 a second), end to end;
  /// its length is how much speech there is. On the calling thread alone.
  ///
  /// Throws a [StateError] without [setVoiceDetector].
  Float32List speech(Float32List samples) {
    final model = _open;
    if (!_hasVoiceDetector) throw StateError('It has no voice detector.');
    TinyasrArguments.samples(samples);
    return _binding.usingSamples(
      samples,
      (address) => _binding.using(samples.length * 4, (out) {
        final count = _binding.lidSpeech(model, address, samples.length, out);
        return _binding.samples(out, count);
      }),
    );
  }

  /// The first 30 seconds of [samples] as a picture of their pitch: a row of
  /// 3000 times for each band, the input of models made like this one.
  Float32List logMel(
    Float32List samples, {
    int sampleRate = TinylidModel.sampleRate,
  }) {
    final model = _open;
    TinyasrArguments.samples(samples);
    _checkRate(sampleRate);
    return _filled(
      _melBands * _melFrames,
      samples,
      (address, out) =>
          _binding.lidLogMel(model, address, samples.length, sampleRate, out),
    );
  }

  static void _checkRate(int sampleRate) =>
      RangeError.checkValueInInterval(sampleRate, 1000, 768000, 'sampleRate');

  /// What [call] writes for [samples]: [count] numbers.
  Float32List _filled(
    int count,
    Float32List samples,
    int Function(int samples, int out) call,
  ) => _binding.usingSamples(
    samples,
    (address) => _binding.using(count * 4, (out) {
      if (call(address, out) != 0) {
        throw const TinyasrException(
          TinyasrFault.identifier,
          'the identifier refused the sound',
        );
      }
      return _binding.samples(out, count);
    }),
  );

  /// Releases it. A second call does nothing.
  void close() {
    if (_isClosed) return;
    _isClosed = true;
    _dropped.detach(this);
    _binding.lidFree(_address);
  }
}
