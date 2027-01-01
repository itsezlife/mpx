import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tinyasr/src/testing/fake_tinyasr_binding.dart';
import 'package:tinyasr/tinyasr.dart';

void main() {
  late FakeTinyasrBinding binding;
  late TinylidModel model;

  // The third number of a file is how many bands a picture of it has.
  final file = Uint8List.sublistView(
    Uint32List.fromList([0x44494c54, 1, 2, 0]),
  );

  TinylidModel load() =>
      TinyasrLibrary.over(binding).loadIdentifier(TinyasrModelData.bytes(file));

  setUp(() {
    binding = FakeTinyasrBinding();
    model = load();
  });
  tearDown(() => expect(binding.blocks, 0, reason: 'memory was not released'));

  test('names a candidate', () {
    final found = model.detect(Float32List(16000), candidates: ['ru', 'uk']);
    expect(found, (language: 'ru', probability: .75));
    expect(binding.calls.last, 'lid_detect ru,uk');
    model.detect(Float32List(16000));
    expect(binding.calls.last, 'lid_detect null');
  });

  test('has room for a candidate longer than the header expects', () {
    final long = 'uz-${'x' * 60}';
    binding.detected = long;
    expect(model.detect(Float32List(1), candidates: [long])?.language, long);
  });

  test('gives null when nobody speaks and fails when it is refused', () {
    binding.detectResult = 0;
    expect(model.detect(Float32List(1)), isNull);
    binding.detectResult = -1;
    expect(
      () => model.detect(Float32List(1)),
      throwsA(isA<TinyasrException>()),
    );
  });

  test('takes no empty list for every language', () {
    for (final candidates in [
      <String>[],
      [' '],
      ['ru,en'],
    ]) {
      expect(
        () => model.detect(Float32List(1), candidates: candidates),
        throwsArgumentError,
      );
    }
  });

  test('gives a number for each language, and restricts only such', () {
    final all = model.predict(Float32List(16000));
    expect(all, hasLength(model.languages.length));
    expect(model.restrict(all, ['ru']), all);
    expect(() => model.restrict(Float32List(2), ['ru']), throwsArgumentError);
    expect(
      () => model.predict(Float32List(1), sampleRate: 999),
      throwsArgumentError,
    );
  });

  test('sizes a picture by the file, not by the header', () {
    expect(model.logMel(Float32List(1)), hasLength(2 * 3000));
  });

  test('finds speech only with a voice detector', () {
    expect(() => model.speech(Float32List(8)), throwsStateError);
    expect(
      () => model.setVoiceDetector(TinyasrModelData.bytes(Uint8List(0))),
      throwsA(
        isA<TinyasrException>().having(
          (e) => e.fault,
          'fault',
          TinyasrFault.voiceDetector,
        ),
      ),
    );
    model.setVoiceDetector(TinyasrModelData.bytes(Uint8List(1)));
    expect(model.speech(Float32List(8)), hasLength(4));
  });

  test('a refused file and a closed identifier', () {
    binding.refusal = 'bad';
    expect(load, throwsA(isA<TinyasrException>()));
    model
      ..close()
      ..close();
    expect(() => model.detect(Float32List(1)), throwsStateError);
    expect(() => model.setThreads(1), throwsStateError);
    expect(binding.identifiers, isEmpty);
  });
}
