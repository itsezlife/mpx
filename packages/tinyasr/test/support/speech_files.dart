import 'dart:typed_data';

/// The sound of `test/files`: a synthetic voice made for these tests.
enum SpeechFile {
  /// One word, which the library once lost in every mode.
  privet('Привет'),

  /// The shortest word.
  da('Да'),

  /// Two sentences with a pause between them, about eight seconds.
  twoSentences('документы');

  const SpeechFile(this.word);

  /// A word that is said in it.
  final String word;

  /// Its name in `test/files`: 16 bits a sample, little-endian.
  String get fileName => switch (this) {
    privet => 'privet.s16',
    da => 'da.s16',
    twoSentences => 'two_sentences.s16',
  };

  /// The samples of [file], as the library takes them.
  static Float32List samplesOf(Uint8List file) {
    final data = ByteData.sublistView(file);
    return Float32List.fromList([
      for (var at = 0; at + 1 < file.length; at += 2)
        data.getInt16(at, Endian.little) / 32768,
    ]);
  }
}
