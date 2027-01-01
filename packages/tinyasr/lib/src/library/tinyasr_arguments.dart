import 'dart:typed_data';

import 'package:tinyasr/src/library/tinyasr_context.dart';

/// What is checked before a call: an argument the library does not check
/// itself, and that would end the process, spoil the run or be misread.
abstract final class TinyasrArguments {
  /// The widest beam taken. The library reserves memory for any number it is
  /// given, and ends the process when there is not enough; past 4 a wider one
  /// hardly changes the text.
  static const maxBeam = 64;

  /// The most threads taken: the library would try to start any number.
  static const maxThreads = 64;

  /// The last core a system's set of them can name.
  static const maxCore = 1023;

  /// 0 is the library's own default.
  static int beam(int beam) =>
      RangeError.checkValueInInterval(beam, 0, maxBeam, 'beam');

  /// 1 is the calling thread alone.
  static int threads(int threads) =>
      RangeError.checkValueInInterval(threads, 1, maxThreads, 'threads');

  /// The numbers a system's set of cores has room for.
  static void cores(Set<int> cores) {
    for (final core in cores) {
      RangeError.checkValueInInterval(core, 0, maxCore, 'cores');
    }
  }

  /// One number that is none stays in the state of a run, and from there on it
  /// hears nothing more.
  static Float32List samples(Float32List samples) {
    for (var i = 0; i < samples.length; i++) {
      if (!samples[i].isFinite) {
        throw ArgumentError.value(samples[i], 'samples[$i]', 'not a number');
      }
    }
    return samples;
  }

  /// A zero byte would end the text there.
  static String text(String text, String name) => text.contains('\u0000')
      ? throw ArgumentError.value(text.length, name, 'holds a zero character')
      : text;

  /// [codes] as the library takes a list, or null for every language.
  ///
  /// An empty list would mean every language there, hardly what a caller with
  /// no candidate means.
  static String? codes(List<String>? codes, String name) {
    if (codes == null) return null;
    if (codes.every((code) => code.trim().isEmpty)) {
      throw ArgumentError.value(codes, name, 'names no language');
    }
    for (final code in codes) {
      if (code.contains(',')) {
        throw ArgumentError.value(code, name, 'one code each');
      }
      text(code, name);
    }
    return codes.join(',');
  }

  /// The texts without zero characters and a score the library can count with.
  static TinyasrContext context(TinyasrContext context) {
    if (context.score case final score? when !score.isFinite || score <= 0) {
      throw ArgumentError.value(score, 'score', 'not above 0');
    }
    for (final part in [
      context.title,
      context.caption,
      context.description,
    ].nonNulls) {
      text(part, 'context');
    }
    return context;
  }
}
