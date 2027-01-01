@TestOn('browser')
library;

import 'package:test/test.dart';
import 'package:tinyasr/testing.dart';
import 'package:tinyasr/tinyasr.dart';

import '../support/recognizer_harness.dart';
import 'speech_fixtures_js.dart';

void main() {
  final fixtures = SpeechFixtures$JS();
  TinyasrRecognizerContract.run(
    () => ModelsHarness.open(
      fixtures,
      () => TinyasrRecognizer(web: testWebFiles),
    ),
    skip: () => fixtures.missing,
  );

  test('the worker opens the module, and says why it has one thread', () async {
    final recognizer = TinyasrRecognizer(threads: 4, web: testWebFiles);
    addTearDown(recognizer.close);
    expect(
      await recognizer.availability(),
      isA<TinyasrAvailable>()
          .having((a) => a.version, 'version', 10)
          .having(
            (a) => a.oneThreadBecause,
            'oneThreadBecause',
            contains('not isolated'),
          ),
    );
  });

  test('a worker that is not there is a library that is not there', () async {
    final recognizer = TinyasrRecognizer(
      web: TinyasrWebFiles(worker: Uri.parse('../nowhere.js')),
    );
    expect(await recognizer.availability(), isA<TinyasrUnavailable>());
    await recognizer.close();
  });
}
