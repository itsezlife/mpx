import 'package:flutter/foundation.dart';
import 'package:mpx_speech/src/models/environment_specific/speech_model_storage_vm.dart'
    if (dart.library.js_interop) 'package:mpx_speech/src/models/environment_specific/speech_model_storage_js.dart';
import 'package:mpx_speech/src/models/speech_model_file.dart';

/// Where files of models stay on the device until somebody deletes them: what
/// a platform does for the store, which makes the decisions.
///
/// A file is named by its SHA-256 alone. It arrives as a part, which outlives
/// a break and a restart, and lands when it is whole.
///
/// ## Contract
///
/// - Nothing but the storage's own files is ever read, changed or deleted.
/// - A file is there whole or not at all: one whose landing was cut short is
///   gone after [open].
/// - [land] checks the hash before it unpacks anything. A part that is not
///   what it should be fails with a [SpeechModelBroken] and stays; any other
///   failure (no space) leaves the part good for another try.
/// - [remove] takes the part, the file and its record, and does nothing where
///   there is none.
///
/// `SpeechModelStorageContract` (in `testing.dart`) holds every implementation
/// to this.
abstract interface class SpeechModelStorage {
  /// The storage of the platform at [place]: the path of a directory of its
  /// own, which it makes when it is missing; in a browser the name of a cache
  /// of its own.
  ///
  /// The directory should be one the system does not clear. On iOS and macOS
  /// the host keeps it out of backups.
  factory SpeechModelStorage(String place) => $openSpeechModelStorage(place);

  /// Says what is here, and clears away what a crash left. Fails where nothing
  /// can be kept.
  Future<SpeechStorageContents> open();

  /// The part of the file [sha256], to go on with at its end.
  Future<SpeechModelPart> part(SpeechFileHash sha256);

  /// Makes the part of [file] the file, unpacked, with [record] beside it.
  Future<void> land(SpeechModelFile file, {required String record});

  /// Whether the file [sha256] landed.
  Future<bool> holds(SpeechFileHash sha256);

  /// The file [sha256], for an engine.
  SpeechModelData dataOf(SpeechFileHash sha256);

  /// Deletes the file [sha256] and its part.
  Future<void> remove(SpeechFileHash sha256);

  /// Keeps [choices] in the place of the ones before.
  Future<void> keepChoices(String choices);

  /// Does [work] on the file [sha256] while nobody else who shares the storage
  /// (another tab) does any.
  Future<T> alone<T>(SpeechFileHash sha256, Future<T> Function() work);
}

/// What a [SpeechModelStorage] has.
@immutable
final class SpeechStorageContents {
  /// Creates the contents.
  const SpeechStorageContents({
    this.records = const {},
    this.parts = const {},
    this.choices,
  });

  /// The record of every file that landed, by its SHA-256.
  final Map<SpeechFileHash, String> records;

  /// How many bytes of a file that did not land are here, by its SHA-256.
  final Map<SpeechFileHash, int> parts;

  /// What [SpeechModelStorage.keepChoices] kept.
  final String? choices;
}

/// The bytes of a file that came so far.
abstract interface class SpeechModelPart {
  /// How many there are.
  int get length;

  /// Puts [bytes] at the end.
  Future<void> add(List<int> bytes);

  /// Keeps what came. Called once, after the last [add].
  Future<void> close();
}

/// A file of a model, as an engine takes it.
@immutable
final class SpeechModelData {
  /// Creates the data of the file [sha256].
  const SpeechModelData({required this.sha256, required this.read, this.path});

  /// What tells the file from others, for a report that it is broken.
  final SpeechFileHash sha256;

  /// The path of the unpacked file; null in a browser.
  final String? path;

  /// Reads the unpacked file whole. Fails when it was deleted.
  final Future<Uint8List> Function() read;

  @override
  bool operator ==(Object other) =>
      other is SpeechModelData && other.sha256 == sha256 && other.path == path;

  @override
  int get hashCode => Object.hash(sha256, path);

  @override
  String toString() => 'SpeechModelData($sha256)';
}

/// A file is not what its hash says, or cannot be unpacked.
final class SpeechModelBroken implements Exception {
  /// Creates the failure.
  const SpeechModelBroken();

  @override
  String toString() => 'SpeechModelBroken()';
}
