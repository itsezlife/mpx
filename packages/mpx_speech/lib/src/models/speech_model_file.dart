import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// What a file is for.
enum SpeechModelKind {
  /// Writes down the languages it lists.
  recogniser,

  /// Finds where somebody speaks. No recogniser works without it.
  detector,

  /// Tells which language is spoken.
  identifier,

  /// Puts a long text into paragraphs.
  paragraphs;

  /// Whether a recogniser is no use without it.
  bool get isRequired => this == detector;
}

/// The SHA-256 of a file, in lower-case hex: what tells it from any other, its
/// other revisions among them.
extension type const SpeechFileHash(String hex) implements String {}

/// One file of a model as a source offers it.
@immutable
final class SpeechModelFile {
  /// Creates an entry that is known to be right: [sha256] is 64 hexadecimal
  /// digits in lower case, and a recogniser has [languages].
  const SpeechModelFile({
    required this.id,
    required this.kind,
    required this.version,
    required this.size,
    required this.sha256,
    this.languages = const [],
    this.location = '',
  });

  /// Creates an entry of a list.
  SpeechModelFile.checked({
    required this.id,
    required this.kind,
    required this.version,
    required this.size,
    required String sha256,
    this.languages = const [],
    this.location = '',
  }) : sha256 = SpeechFileHash(sha256.toLowerCase()) {
    if (!isSha256(this.sha256)) {
      throw FormatException('sha256 of $id is not a hash', sha256);
    }
    if (size <= 0) throw FormatException('size of $id is not positive', size);
    if (id.isEmpty) throw const FormatException('id is empty');
    if (kind == SpeechModelKind.recogniser && languages.isEmpty) {
      throw FormatException('languages of $id are empty');
    }
  }

  /// What tells it from other files, the same in every revision of it. A file
  /// for other languages is another one and has an [id] of its own.
  final SpeechModelId id;

  /// What it is for.
  final SpeechModelKind kind;

  /// The languages it is offered for, by the tags it knows them by; a language
  /// with more than one tag can be written in more than one way. Empty unless
  /// it is a recogniser.
  final List<SpokenLanguage> languages;

  /// The version of the engine that reads it, and the later ones do.
  final int version;

  /// The bytes to fetch.
  final int size;

  /// The SHA-256 of those bytes, in lower case. Another hash is another
  /// revision.
  final SpeechFileHash sha256;

  /// Where its source finds it. Nobody else reads it.
  final String location;

  /// Whether [text] can be the [sha256] of a file.
  static bool isSha256(String text) => _sha256.hasMatch(text);

  static final RegExp _sha256 = RegExp(r'^[0-9a-f]{64}$');

  @override
  bool operator ==(Object other) =>
      other is SpeechModelFile &&
      other.id == id &&
      other.kind == kind &&
      listEquals(other.languages, languages) &&
      other.version == version &&
      other.size == size &&
      other.sha256 == sha256 &&
      other.location == location;

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    Object.hashAll(languages),
    version,
    size,
    sha256,
    location,
  );

  @override
  String toString() => 'SpeechModelFile($id, ${kind.name}, $size)';
}
