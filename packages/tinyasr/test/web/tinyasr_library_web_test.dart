@TestOn('browser')
library;

import 'package:test/test.dart';
import 'package:tinyasr/tinyasr.dart';

import '../support/library_suite.dart';
import 'speech_fixtures_js.dart';

void main() {
  Future<TinyasrLibrary> open() => TinyasrLibrary.open(web: testWebFiles);

  test('this browser can run it, and a page on one thread only', () {
    expect(
      TinyasrLibrary.availability,
      isA<TinyasrAvailable>()
          .having((a) => a.version, 'version', 10)
          .having((a) => a.oneThreadBecause, 'oneThreadBecause', isNotNull),
    );
  });

  test('threads asked for in a page are refused with the reason', () async {
    final library = await TinyasrLibrary.open(web: testWebFiles, webThreads: 4);
    expect(library.oneThreadBecause, contains('worker'));
    expect(library.version, 10);
  });

  for (final (name, url) in [
    ('that is not there', '../nowhere.wasm'),
    ('that is another file', '../packages/tinyasr/assets/tinyasr_thread.js'),
  ]) {
    test('a module $name is a failure with its address', () {
      expect(
        TinyasrLibrary.open(web: TinyasrWebFiles(module: Uri.parse(url))),
        throwsA(
          isA<TinyasrException>()
              .having((e) => e.fault, 'fault', TinyasrFault.library)
              .having((e) => e.message, 'message', contains(url.substring(3))),
        ),
      );
    });
  }

  test(
    'a call that breaks the module ends the library, not the page',
    () async {
      final binding = (await open()).binding;
      final crashed = throwsA(
        isA<TinyasrException>().having(
          (e) => e.fault,
          'fault',
          TinyasrFault.crashed,
        ),
      );
      expect(() => binding.langCount(0xfffffff0), crashed);
      expect(binding.version, crashed);
      binding.release(16, 16);
      expect((await open()).version, 10);
    },
  );

  LibrarySuite.withoutModels(open);
  LibrarySuite.withModels(open, SpeechFixtures$JS());
}
