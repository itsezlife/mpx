import 'package:test/test.dart';
import 'package:tinyasr/tinyasr.dart';

import '../support/library_suite.dart';
import '../support/speech_fixtures_vm.dart';

void main() {
  test('the library the hook delivered loads and tells its version', () {
    expect(
      TinyasrLibrary.availability,
      isA<TinyasrAvailable>()
          .having((a) => a.version, 'version', 10)
          .having((a) => a.oneThreadBecause, 'oneThreadBecause', isNull),
    );
  });

  LibrarySuite.withoutModels(TinyasrLibrary.open);
  LibrarySuite.withModels(TinyasrLibrary.open, const SpeechFixtures$VM());
  group('models as bytes', () {
    LibrarySuite.withModels(
      TinyasrLibrary.open,
      const SpeechFixtures$VM(asBytes: true),
    );
  });
}
