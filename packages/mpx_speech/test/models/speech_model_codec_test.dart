import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/models/pinned_speech_models.dart';
import 'package:mpx_speech/src/models/speech_model_codec.dart';

void main() {
  const files = SpeechModelFileCodec();
  const choices = SpeechChoicesCodec();

  test('a record gives back the file', () {
    for (final file in PinnedSpeechModels.files) {
      expect(files.decode(files.encode(file)), file);
    }
  });

  test('a record that is wrong fails with the name of the field', () {
    final good =
        jsonDecode(files.encode(PinnedSpeechModels.files.first))
            as Map<String, Object?>;
    for (final (field, value) in [
      ('format', 2),
      ('id', 7),
      ('kind', 'chorus'),
      ('languages', [1]),
      ('version', null),
      ('size', 0),
      ('sha256', '../../passwords'),
      ('location', false),
    ]) {
      expect(
        () => files.decode(jsonEncode({...good, field: value})),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains(field),
          ),
        ),
        reason: field,
      );
    }
    expect(() => files.decode('[]'), throwsFormatException);
    expect(() => files.decode('{'), throwsFormatException);
  });

  test('choices are given back', () {
    const given = (
      chosen: [SpokenLanguage('en'), SpokenLanguage('uz')],
      variants: [SpokenLanguage('uz-Cyrl')],
      paused: [SpeechModelId('en-ru')],
    );
    final read = choices.decode(choices.encode(given));
    expect(read.chosen, given.chosen);
    expect(read.variants, given.variants);
    expect(read.paused, given.paused);
  });

  test('choices kept before there were pauses are read', () {
    final read = choices.decode('{"format":1,"chosen":["en"],"variants":[]}');
    expect(read.chosen, [const SpokenLanguage('en')]);
    expect(read.paused, isEmpty);
  });
}
