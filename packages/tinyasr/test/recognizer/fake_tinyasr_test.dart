import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tinyasr/testing.dart';
import 'package:tinyasr/tinyasr.dart';

final class _Harness implements TinyasrRecognizerHarness {
  final FakeTinyasr fake = FakeTinyasr(languages: ['en', 'ru']);

  @override
  TinyasrRecognizer create() => fake.recognizer();

  @override
  TinyasrModelData get recognizer => const TinyasrModelData.file('ru.tzf');

  @override
  TinyasrModelData get voiceDetector => TinyasrModelData.bytes(Uint8List(8));

  @override
  TinyasrModelData get identifier => const TinyasrModelData.file('lid.bin');

  @override
  TinyasrModelData get refused => const TinyasrModelData.file('missing.tzf');

  @override
  String get language => 'ru';

  @override
  Float32List get speech => Float32List(3 * 16000);
}

void main() {
  TinyasrRecognizerContract.run(() async => _Harness());

  late FakeTinyasr fake;
  late TinyasrRecognizer recognizer;
  setUp(() => recognizer = (fake = FakeTinyasr()).recognizer());
  tearDown(() async {
    fake.resume();
    await recognizer.close();
    expect(fake.loaded, 0);
    expect(fake.running, 0);
  });

  Future<TinyasrLoadedModels> load() => recognizer.loadModels(
    recognizer: const TinyasrModelData.file('a'),
    voiceDetector: const TinyasrModelData.file('b'),
  );

  Stream<Float32List> seconds(int count) =>
      Stream.fromIterable(List.generate(count, (_) => Float32List(16000)));

  test('says its words', () async {
    final events = await (await load())
        .startFile(language: 'en', sound: seconds(2))
        .events
        .toList();
    expect(
      events.whereType<TinyasrCommitted>().map(
        (event) => TinyasrWord.textOf(event.words),
      ),
      ['one', 'two'],
    );
  });

  test('without a library says so and fails the rest', () async {
    fake.isAvailable = false;
    expect(
      await recognizer.availability(),
      isA<TinyasrUnavailable>().having(
        (a) => a.reason,
        'reason',
        'there is no library',
      ),
    );
    await expectLater(
      load(),
      throwsA(
        isA<TinyasrException>().having(
          (e) => e.fault,
          'fault',
          TinyasrFault.library,
        ),
      ),
    );
  });

  test('a cancel waits for no more than the step that runs', () async {
    final models = await load();
    fake.hold();
    final run = models.startFile(language: 'en', sound: seconds(3));
    await pumpEventQueue();
    expect(fake.running, 1);
    await run.cancel();
    expect(fake.running, 0);
  });

  test('live sound goes before a recording that waits for its step', () async {
    final models = await load();
    fake.hold();
    final order = <String>[];
    models
        .startFile(language: 'en', sound: seconds(3))
        .events
        .listen((_) => order.add('file'));
    await pumpEventQueue();
    order.clear();
    final live = models.startLive(language: 'en')
      ..add(Float32List(16000))
      ..finish();
    live.events.listen((_) => order.add('live'));
    await pumpEventQueue();
    fake.resume();
    await pumpEventQueue(times: 200);
    expect(order.first, 'live');
    expect(order.lastIndexOf('live'), lessThan(order.indexOf('file')));
  });

  test('a recording takes its sound only as it is heard', () async {
    final models = await load();
    fake.hold();
    var taken = 0;
    final run = models.startFile(
      language: 'en',
      sound: seconds(20).map((chunk) {
        taken++;
        return chunk;
      }),
    );
    await pumpEventQueue();
    expect(taken, lessThanOrEqualTo(3));
    fake.resume();
    await run.events.last;
    expect(taken, 20);
  });

  test('a breakdown fails every run and every later call', () async {
    final models = await load();
    final live = models.startLive(language: 'en');
    fake.breakDown();
    final file = models.startFile(language: 'en', sound: seconds(1));
    final crashed = isA<TinyasrFailed>().having(
      (e) => e.reason.fault,
      'fault',
      TinyasrFault.crashed,
    );
    expect(await file.events.last, crashed);
    expect(await live.events.last, crashed);
    expect(await models.startLive(language: 'en').events.last, crashed);
    await expectLater(load(), throwsA(isA<TinyasrException>()));
  });

  test('tells live what it was told to', () async {
    const pause = TinyasrPhraseEnd(
      at: Duration(milliseconds: 1500),
      probability: .9,
    );
    fake.tellLive([pause]);
    final run = (await load()).startLive(language: 'en')
      ..add(Float32List(1600))
      ..finish();
    expect(await run.events.toList(), contains(pause));
  });

  test('finds the language and how much was said', () async {
    fake
      ..spoken = 'ru'
      ..probability = .5
      ..speechShare = .25;
    final identifier = await recognizer.loadIdentifier(
      model: const TinyasrModelData.file('a'),
      voiceDetector: const TinyasrModelData.file('b'),
    );
    expect(
      await identifier.identify(Float32List(64000)),
      const TinyasrSpokenLanguage(
        language: 'ru',
        probability: .5,
        speech: Duration(seconds: 1),
      ),
    );
    fake.spoken = null;
    expect((await identifier.identify(Float32List(16))).language, isNull);
  });
}
