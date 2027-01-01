import 'package:flutter/foundation.dart';
import 'package:mpx_speech/src/engine/environment_specific/speech_processor_vm.dart'
    if (dart.library.js_interop) 'package:mpx_speech/src/engine/environment_specific/speech_processor_js.dart';

/// What the device computes with, as far as it says: what threads and beams
/// are chosen by.
@immutable
final class SpeechProcessor {
  /// Describes a processor.
  const SpeechProcessor({
    this.cores = 1,
    this.capacities = const [],
    this.performanceCores,
    this.isSlow = false,
  });

  /// The processor of this device. Read once, from small files and calls of
  /// the system.
  static final SpeechProcessor current = $readSpeechProcessor();

  /// How many cores there are. Where the system counts only threads, that
  /// many.
  final int cores;

  /// How fast each core is, by its number, in the system's own measure; empty
  /// where it is not told.
  final List<int> capacities;

  /// How many of them are made for speed, where the system says it.
  final int? performanceCores;

  /// Whether it has no instructions for the arithmetic of models.
  final bool isSlow;

  @override
  bool operator ==(Object other) =>
      other is SpeechProcessor &&
      other.cores == cores &&
      listEquals(other.capacities, capacities) &&
      other.performanceCores == performanceCores &&
      other.isSlow == isSlow;

  @override
  int get hashCode =>
      Object.hash(cores, Object.hashAll(capacities), performanceCores, isSlow);

  @override
  String toString() =>
      'SpeechProcessor($cores cores, rated $capacities, '
      '$performanceCores for speed${isSlow ? ', slow' : ''})';
}
