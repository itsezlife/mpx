import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_speech/mpx_speech.dart';
import 'package:mpx_speech/testing.dart';
import 'package:tinyasr/testing.dart';

const _en = SpokenLanguage('en');
const _de = SpokenLanguage('de');
const _ru = SpokenLanguage('ru');
const _uz = SpokenLanguage('uz');

void main() {
  late FakeTinyasr library;
  late FakeSpeechEngine engine;
  late FakeSpeechModelSource source;
  late FakeSpeechModelStorage storage;
  late SpeechModelStore models;
  late FakeOggOpusCodec codec;
  late List<SpokenLanguage> candidates;
  late DeviceClipRecogniser recogniser;
  late List<ClipFile> opened;

  void start({
    SpeechEnginePolicy policy = const SpeechEnginePolicy(),
    SpeechFetchPolicy fetches = const SpeechFetchPolicy(goesOnAfter: []),
    ClipHearingPolicy hears = const ClipHearingPolicy(
      tellsEvery: Duration.zero,
    ),
    ClipSounds? sounds,
    OggOpusCodec? reads,
  }) {
    models = SpeechModelStore(
      storage: storage,
      source: source,
      policy: fetches,
    );
    engine = FakeSpeechEngine(
      policy: policy,
      library: library,
      discard: (file) => models.discard(file),
    );
    recogniser = DeviceClipRecogniser(
      engine: engine.engine,
      models: models,
      codec: reads ?? codec,
      sounds: sounds,
      candidates: () => candidates,
      policy: hears,
    );
  }

  /// Fetches what [language] needs, as a person who asks for it.
  Future<void> install(SpokenLanguage language) async {
    await models.lookAgain();
    models.download(language);
    await pumpEventQueue();
    while (source.reading.isNotEmpty) {
      source.arrive();
      await pumpEventQueue();
    }
  }

  setUp(() {
    library = FakeTinyasr(languages: ['en', 'de', 'ru', 'uz-Latn', 'uz-Cyrl'])
      ..shares = {'en': .9, 'de': .05, 'other': .05};
    source = FakeSpeechModelSource();
    storage = FakeSpeechModelStorage();
    codec = FakeOggOpusCodec();
    candidates = [_en];
    opened = [];
    start();
  });

  tearDown(() async {
    library.resume();
    await recogniser.dispose();
    await engine.engine.dispose();
    models.dispose();
    expect(opened.every((file) => file.isReleased), isTrue);
    expect(library.running, 0);
  });

  /// Silence, and a second of sound in the middle of every three.
  Float32List sound(int seconds) => Float32List.fromList([
    for (var i = 0; i < seconds * 48000; i++)
      if (i ~/ 48000 % 3 == 1) (i ~/ 60).isEven ? .3 : -.3 else 0,
  ]);

  Uint8List file([int seconds = 3]) => FakeOggOpusCodec.fileOf(sound(seconds));

  SpokenClip clip({
    Object? key,
    Uint8List? bytes,
    String mimeType = 'audio/ogg',
    Duration? duration,
    SpeechContext context = const SpeechContext(),
  }) => SpokenClip(
    key: key ?? Object(),
    mimeType: mimeType,
    duration: duration,
    context: context,
    open: () async {
      final lent = ClipFile.bytes(bytes ?? file());
      opened.add(lent);
      return lent;
    },
  );

  Future<ClipHearing> last(SpokenClip clip, {SpokenLanguage? language}) =>
      recogniser.hear(clip, language: language).last;

  Future<void> expectFailed(
    SpokenClip clip,
    SpeechFailure reason, {
    SpokenLanguage? language,
  }) async =>
      expect(await last(clip, language: language), ClipHearing.failed(reason));

  String textOf(ClipHearing hearing) =>
      (hearing as ClipHearing$Heard).speech.text.text;

  /// Until [isSo] of an event of [events] is true.
  Future<void> until(
    List<ClipHearing> events,
    bool Function(ClipHearing event) isSo,
  ) async {
    while (!events.any(isSo)) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
  }

  ClipRecogniserContract.run(() async {
    await recogniser.dispose();
    await engine.engine.dispose();
    models.dispose();
    final silent = FakeOggOpusCodec.fileOf(Float32List(48000));
    start(
      reads: _Codec((file) {
        library.words = file.length == silent.length ? [] : ['one', 'two'];
      }),
    );
    await install(_en);
    return ClipRecogniserHarness(
      recogniser: recogniser,
      spoken: file(),
      silent: silent,
      unheardMimeType: 'video/mp4',
      settle: () => Future.delayed(const Duration(milliseconds: 100)),
    );
  });

  group('a recording', () {
    test('is heard in the language that was told from it', () async {
      await install(_en);
      candidates = [_ru];
      final events = await recogniser.hear(clip()).toList();
      expect(events.first, const ClipHearing.waiting());
      expect(events[1], const ClipHearing.hearing());
      final shared = source.files!.firstWhere((file) => file.id == 'shared');
      final heard = (events.last as ClipHearing$Heard).speech;
      expect(heard.language, _en);
      expect(heard.text.text, 'one two three');
      expect(
        heard.writer,
        SpeechWriter(
          place: SpeechPlace.device,
          name: 'shared-${shared.sha256.substring(0, 8)}',
        ),
      );
    });

    test('has words timed from its own start', () async {
      await install(_en);
      final heard = await last(clip(), language: _en) as ClipHearing$Heard;
      // The library has them at whole seconds of what it hears.
      expect(
        [for (final word in heard.speech.text.words) word.start.inMilliseconds],
        [0, 750, 1750],
      );
    });

    test('tells its text while it comes, and not too often', () async {
      await install(_en);
      library.words = [for (var i = 0; i < 9; i++) '$i'];
      int told(List<ClipHearing> events) => events
          .where((e) => e is ClipHearing$Hearing && !e.text.isEmpty)
          .length;
      final often = await recogniser
          .hear(clip(bytes: file(9)), language: _en)
          .toList();
      expect(told(often), greaterThan(2));

      await recogniser.dispose();
      recogniser = DeviceClipRecogniser(
        engine: engine.engine,
        models: models,
        codec: codec,
      );
      final seldom = await recogniser
          .hear(clip(bytes: file(9)), language: _en)
          .toList();
      expect(told(seldom), 1);
      expect(textOf(seldom.last), '0 1 2 3 4 5 6 7 8');
    });

    test('tells what came in the pause between two texts', () async {
      await install(_en);
      await recogniser.dispose();
      recogniser = DeviceClipRecogniser(
        engine: engine.engine,
        models: models,
        codec: codec,
        policy: const ClipHearingPolicy(
          tellsEvery: Duration(milliseconds: 50),
          piece: Duration(seconds: 1),
        ),
      );
      library.words = [for (var i = 0; i < 90; i++) 'w'];
      final events = <ClipHearing>[];
      final done = recogniser
          .hear(clip(bytes: file(90)), language: _en)
          .forEach(events.add);
      await until(events, (e) => e is ClipHearing$Hearing && !e.text.isEmpty);
      library.hold();
      final before = events.length;
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(events.length, lessThanOrEqualTo(before + 1));
      final text = (events.last as ClipHearing$Hearing).text;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect((events.last as ClipHearing$Hearing).text, text);
      library.resume();
      await done;
      expect(events.last, isA<ClipHearing$Heard>());
    });

    test('is given what is written around it', () async {
      await install(_en);
      await last(
        clip(context: const SpeechContext(title: 'Anna')),
        language: _en,
      );
      expect(library.calls, contains(contains('Anna')));
    });

    test('in another kind of file is read by the platform', () async {
      final sounds = FakeClipSounds(
        samples: sound(3),
        sampleRate: 24000,
        channels: 2,
      );
      await recogniser.dispose();
      recogniser = DeviceClipRecogniser(
        engine: engine.engine,
        models: models,
        codec: codec,
        sounds: sounds,
      );
      await install(_en);
      final heard = await last(
        clip(mimeType: 'Video/MP4; codecs="avc1"'),
        language: _en,
      );
      expect(textOf(heard), 'one two three');
      expect(sounds.openSounds, 0);
    });

    test('is never asked for whole', () async {
      await install(_en);
      final sounds = _Sounds(seconds: 60);
      await recogniser.dispose();
      recogniser = DeviceClipRecogniser(
        engine: engine.engine,
        models: models,
        sounds: sounds,
      );
      await last(clip(mimeType: 'video/mp4'), language: _en);
      expect(sounds.counts.toSet(), {4 * 16000});
      expect(sounds.counts.length, 16);
      expect(sounds.isClosed, isTrue);
    });
  });

  group('the queue', () {
    test('hears one at a time, in order, and opens no file before', () async {
      await install(_en);
      final order = <String>[];
      await [
        for (final name in ['a', 'b', 'c'])
          recogniser.hear(clip(key: name), language: _en).forEach((event) {
            expect(
              opened.where((file) => !file.isReleased).length,
              lessThan(2),
            );
            if (event is ClipHearing$Heard) order.add(name);
          }),
      ].wait;
      expect(order, ['a', 'b', 'c']);
    });

    test('hears who asks the moment the one before ends', () async {
      await install(_en);
      final next = Completer<ClipHearing>();
      recogniser.hear(clip(), language: _en).listen((event) {
        if (event is! ClipHearing$Heard) return;
        next.complete(last(clip(), language: _en));
      });
      expect(await next.future, isA<ClipHearing$Heard>());
    });

    test('joins who asks for the same', () async {
      await install(_en);
      library.hold();
      final first = <ClipHearing>[];
      final done = recogniser
          .hear(clip(key: 'a'), language: _en)
          .forEach(first.add);
      await until(first, (e) => e is ClipHearing$Hearing);
      final second = recogniser.hear(clip(key: 'a'), language: _en).toList();
      library.resume();
      await done;
      final events = await second;
      expect(events.first, isA<ClipHearing$Hearing>());
      expect(events.last, first.last);
      expect(opened, hasLength(1));
      // In another language it is another request.
      await [
        last(clip(key: 'a'), language: _en),
        last(clip(key: 'a'), language: _de),
      ].wait;
      expect(opened, hasLength(3));
    });

    test(
      'goes on for one when the other leaves, and stops with both',
      () async {
        await install(_en);
        library.hold();
        final events = <ClipHearing>[];
        final one = recogniser
            .hear(clip(key: 'a'), language: _en)
            .listen(events.add);
        final two = last(clip(key: 'a'), language: _en);
        await until(events, (e) => e is ClipHearing$Hearing);
        await one.cancel();
        library.resume();
        expect(textOf(await two), 'one two three');

        library.hold();
        final three = recogniser.hear(clip(), language: _en).listen(events.add);
        events.clear();
        await until(events, (e) => e is ClipHearing$Hearing);
        await three.cancel();
        library.resume();
        // The next has the engine.
        expect(textOf(await last(clip(), language: _en)), 'one two three');
        expect(opened[1].isReleased, isTrue);
      },
    );

    test('forgets who leaves while it waits', () async {
      await install(_en);
      final first = last(clip(), language: _en);
      final second = recogniser.hear(clip(), language: _en).listen((_) {});
      await second.cancel();
      await first;
      await last(clip(), language: _en);
      expect(opened, hasLength(2));
    });

    test('gives way to live speech, and the same one is first again', () async {
      await install(_en);
      library
        ..words = [for (var i = 0; i < 60; i++) 'w$i']
        ..hold();
      final events = <ClipHearing>[];
      final order = <String>[];
      final first = recogniser.hear(clip(bytes: file(60))).forEach(events.add);
      unawaited(first.then((_) => order.add('first')));
      final second = last(
        clip(),
        language: _en,
      ).then((_) => order.add('second'));
      await until(events, (e) => e is ClipHearing$Hearing);
      library.resume();
      await until(events, (e) => e is ClipHearing$Hearing && !e.text.isEmpty);

      final live = engine.engine.turn(SpeechPriority.live);
      final asked = library.calls.where((c) => c.startsWith('lid_predict'));
      final identified = asked.length;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(events.last, const ClipHearing.waiting());
      expect(order, isEmpty);

      final before = events.length;
      await live.end();
      await first;
      await second;
      expect(order, ['first', 'second']);
      // From its beginning, without asking for the language again.
      expect(events[before], const ClipHearing.hearing());
      expect(textOf(events.last), startsWith('w0 w1 '));
      expect(asked.length, identified);
      // The file was lent once.
      expect(opened, hasLength(2));
    });

    test('waits while the device is hot', () async {
      await install(_en);
      engine.isHot.value = true;
      final events = <ClipHearing>[];
      final done = recogniser.hear(clip(), language: _en).forEach(events.add);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(events, [const ClipHearing.waiting()]);
      engine.isHot.value = false;
      await done;
      expect(events.last, isA<ClipHearing$Heard>());
    });
  });

  group('the language', () {
    test('of a recording nobody is sure about is one that is here', () async {
      await install(_en);
      library.shares = {'uz': .45, 'en': .3, 'other': .25};
      final heard = await last(clip()) as ClipHearing$Heard;
      expect(heard.speech.language, _en);
    });

    test('is the likeliest where no identifier comes', () async {
      source.files = [
        for (final file in source.files!)
          if (file.id != 'identifier') file,
      ];
      candidates = [_de];
      start();
      await install(_en);
      final heard = await last(clip()) as ClipHearing$Heard;
      expect(heard.speech.language, _de);
    });

    test('is the likeliest when too little is said', () async {
      await install(_en);
      library.shares = {'uz': .99, 'other': .01};
      final quiet = FakeOggOpusCodec.fileOf(Float32List(3 * 48000));
      final heard = await last(clip(bytes: quiet)) as ClipHearing$Heard;
      expect(heard.speech.language, _en);
      expect(library.calls.where((c) => c.startsWith('lid_')), isEmpty);
    });
  });

  group('a model that is missing', () {
    test('is fetched, and the engine is free meanwhile', () async {
      await install(_en);
      library.shares = {'uz': .95, 'other': .05};
      final events = <ClipHearing>[];
      final done = recogniser.hear(clip()).forEach(events.add);
      await until(events, (e) => e is ClipHearing$Downloading);
      expect(
        events.last,
        isA<ClipHearing$Downloading>()
            .having((e) => e.language?.isSameBase(_uz), 'language', isTrue)
            .having((e) => e.download.total, 'total', 500),
      );
      final other = engine.engine.turn(SpeechPriority.clip);
      await other.begun;
      await other.end();
      source.arrive();
      await done;
      final heard = (events.last as ClipHearing$Heard).speech;
      expect(heard.language, const SpokenLanguage('uz-Latn'));
      expect(opened, hasLength(1));
    });

    test('is not fetched where that is not allowed', () async {
      models.policy = const SpeechFetchPolicy(missingOn: {});
      await expectFailed(
        clip(),
        const SpeechFailure.noModel(language: _en),
        language: _en,
      );
    });

    test('may not arrive', () async {
      final failed = expectFailed(
        clip(),
        const SpeechFailure.noModel(language: _en, fetchFailed: true),
        language: _en,
      );
      while (source.reading.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      source.fail();
      await failed;
    });

    test('is not known without a list, which is asked for again', () async {
      await models.lookAgain();
      source.files = null;
      storage = FakeSpeechModelStorage();
      await recogniser.dispose();
      start();
      await expectFailed(
        clip(),
        const SpeechFailure.noModel(language: _en, fetchFailed: true),
        language: _en,
      );
      await expectFailed(
        clip(),
        const SpeechFailure.noModel(fetchFailed: true),
      );
      source.files = FakeSpeechModelSource.sample;
      await install(_en);
      expect(textOf(await last(clip(), language: _en)), 'one two three');
    });
  });

  test('who asks for a text asks for its model where the policy says '
      'so', () async {
    await recogniser.dispose();
    for (final asks in [false, true]) {
      start(
        fetches: SpeechFetchPolicy.whenAsked,
        hears: ClipHearingPolicy(tellsEvery: Duration.zero, asksForModel: asks),
      );
      final ends = last(clip(), language: _en);
      await pumpEventQueue();
      expect(source.reading.isNotEmpty, asks);
      while (source.reading.isNotEmpty) {
        source.arrive();
        await pumpEventQueue();
      }
      expect(
        await ends,
        asks
            ? isA<ClipHearing$Heard>()
            : const ClipHearing.failed(SpeechFailure.noModel(language: _en)),
      );
      if (!asks) await recogniser.dispose();
    }
  });

  for (final (platform, asks) in [
    (SoundPlatform.android, false),
    (SoundPlatform.ios, true),
    (SoundPlatform.desktop, false),
    (SoundPlatform.web, true),
  ]) {
    test('the preset of ${platform.name}', () {
      expect(ClipHearingPolicy.of(platform).asksForModel, asks);
    });
  }

  group('it says why not:', () {
    test('no library', () async {
      await install(_en);
      library.isAvailable = false;
      var told = 0;
      recogniser.refusals.addListener(() => told++);
      expect(recogniser.refusalOf(clip()), isNull);
      await expectFailed(
        clip(),
        const SpeechFailure.unavailable(),
        language: _en,
      );
      expect(told, 1);
      expect(recogniser.refusalOf(clip()), const SpeechFailure.unavailable());
    });

    test('an engine that did not open, this time', () async {
      await install(_en);
      await recogniser.dispose();
      start(policy: const SpeechEnginePolicy(opensAgainAfter: Duration.zero));
      library.starts = false;
      await expectFailed(clip(), const SpeechFailure.failed(), language: _en);
      expect(recogniser.refusalOf(clip()), isNull);

      library.starts = true;
      await pumpEventQueue();
      expect(await last(clip(), language: _en), isA<ClipHearing$Heard>());
    });

    test('no place for models', () async {
      storage.isMissing = true;
      await recogniser.dispose();
      start();
      await expectFailed(
        clip(),
        const SpeechFailure.unavailable(),
        language: _en,
      );
      expect(recogniser.refusalOf(clip()), const SpeechFailure.unavailable());
    });

    test('a language that cannot be told, nor guessed', () async {
      source.files = [
        for (final file in source.files!)
          if (file.languages.isEmpty) file,
      ];
      start();
      await models.lookAgain();
      library.shares = {'other': 1};
      final events = recogniser.hear(clip()).toList();
      await pumpEventQueue();
      while (source.reading.isNotEmpty) {
        source.arrive();
        await pumpEventQueue();
      }
      expect(
        (await events).last,
        const ClipHearing.failed(SpeechFailure.languageNotSupported()),
      );
      await expectFailed(
        clip(bytes: FakeOggOpusCodec.fileOf(Float32List(48000))),
        const SpeechFailure.languageUnknown(),
      );
    });

    test('a language nothing writes', () async {
      await install(_en);
      await expectFailed(
        clip(),
        const SpeechFailure.languageNotSupported(_ru),
        language: _ru,
      );
      library.shares = {'ru': .95, 'other': .05};
      await expectFailed(clip(), const SpeechFailure.languageNotSupported(_ru));
    });

    test('too long, by what is known, by the file, and by reading', () async {
      const longest = Duration(seconds: 20);
      const reason = SpeechFailure.tooLong(longest);
      final sounds = _Sounds(seconds: 30);
      await recogniser.dispose();
      start(
        policy: const SpeechEnginePolicy(longestClip: longest),
        sounds: sounds,
      );
      await install(_en);
      final known = clip(duration: const Duration(seconds: 21));
      expect(recogniser.refusalOf(known), reason);
      await expectFailed(known, reason);
      expect(opened, isEmpty);
      await expectFailed(clip(bytes: file(21)), reason, language: _en);
      for (final language in [_en, null]) {
        await expectFailed(
          clip(mimeType: 'video/mp4'),
          reason,
          language: language,
        );
      }
      expect(
        textOf(
          await last(
            clip(duration: longest, bytes: file(20)),
            language: _en,
          ),
        ),
        isNotEmpty,
      );
    });

    test('nothing said', () async {
      await install(_en);
      library.words = [];
      await expectFailed(clip(), const SpeechFailure.noSpeech());
    });

    test('no sound, or none that is read here', () async {
      await install(_en);
      for (final (code, reason) in [
        (ClipSoundFailed.noSound, const SpeechFailure.noSpeech()),
        (ClipSoundFailed.unsupported, const SpeechFailure.soundNotSupported()),
        (ClipSoundFailed.unreadable, const SpeechFailure.failed()),
      ]) {
        for (final afterPieces in [null, 2]) {
          await recogniser.dispose();
          recogniser = DeviceClipRecogniser(
            engine: engine.engine,
            models: models,
            sounds: _Sounds(
              seconds: 30,
              failure: ClipSoundFailed(code),
              afterPieces: afterPieces,
            ),
          );
          await expectFailed(
            clip(mimeType: 'video/mp4'),
            reason,
            language: _en,
          );
        }
      }
    });

    test('a file that is no sound', () async {
      await install(_en);
      await expectFailed(
        clip(bytes: Uint8List(3)),
        const SpeechFailure.failed(),
        language: _en,
      );
    });

    test(
      'a file that does not come, and gives back one that is late',
      () async {
        await install(_en);
        await recogniser.dispose();
        recogniser = DeviceClipRecogniser(
          engine: engine.engine,
          models: models,
          codec: codec,
          policy: const ClipHearingPolicy(
            waitsForFile: Duration(milliseconds: 20),
          ),
        );
        final coming = Completer<ClipFile>();
        await expectFailed(
          SpokenClip(
            key: 'late',
            mimeType: 'audio/ogg',
            open: () => coming.future,
          ),
          const SpeechFailure.unreachable(),
        );
        final late = ClipFile.bytes(file());
        coming.complete(late);
        await pumpEventQueue();
        expect(late.isReleased, isTrue);
      },
    );

    test('an engine that breaks down twice; once it is heard again', () async {
      await install(_en);
      final events = <ClipHearing>[];
      library.hold();
      final done = recogniser.hear(clip(), language: _en).forEach(events.add);
      await until(events, (e) => e is ClipHearing$Hearing);
      library
        ..breakDown()
        ..resume();
      await done;
      expect(textOf(events.last), 'one two three');
      expect(engine.setups, hasLength(2));

      await recogniser.dispose();
      start(policy: const SpeechEnginePolicy(retriesAfterCrash: 0));
      await install(_en);
      library.breakDown();
      await expectFailed(clip(), const SpeechFailure.failed(), language: _en);
    });

    test('a warning about memory', () async {
      await install(_en);
      library.hold();
      final events = <ClipHearing>[];
      final done = recogniser.hear(clip(), language: _en).forEach(events.add);
      await until(events, (e) => e is ClipHearing$Hearing);
      engine.warnOfMemory();
      library.resume();
      await done;
      expect(events.last, const ClipHearing.failed(SpeechFailure.failed()));
    });

    test('a model that does not load', () async {
      await install(_en);
      library.refusal = 'not a model';
      await expectFailed(
        clip(),
        const SpeechFailure.noModel(language: _en, fetchFailed: true),
        language: _en,
      );
      expect(engine.discarded, hasLength(1));
    });
  });

  test('a model that was only gone is fetched again', () async {
    await install(_en);
    final shared = source.files!.firstWhere((file) => file.id == 'shared');
    await storage.remove(shared.sha256);
    final events = <ClipHearing>[];
    final done = recogniser.hear(clip(), language: _en).forEach(events.add);
    await until(events, (e) => e is ClipHearing$Downloading);
    source.arrive();
    await done;
    expect(textOf(events.last), 'one two three');
  });

  test('disposed, it ends what runs and what waits', () async {
    await install(_en);
    library.hold();
    final first = last(clip(), language: _en);
    final second = last(clip(), language: _en);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final gone = recogniser.dispose();
    library.resume();
    await gone;
    const over = ClipHearing.failed(SpeechFailure.unavailable());
    expect(await first, over);
    expect(await second, over);
    await expectFailed(clip(), const SpeechFailure.unavailable());
  });
}

/// The fake codec, which tells what it opens.
final class _Codec implements OggOpusCodec {
  _Codec(this._onOpen);

  final void Function(Uint8List file) _onOpen;
  final FakeOggOpusCodec _codec = FakeOggOpusCodec();

  @override
  bool get isAvailable => true;

  @override
  Future<OggOpusDecoder> openDecoder(Uint8List file) {
    _onOpen(file);
    return _codec.openDecoder(file);
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Videos that do not say how long they are, and can fail.
final class _Sounds implements ClipSounds, ClipSound {
  _Sounds({required this.seconds, this.failure, this.afterPieces});

  final int seconds;
  final ClipSoundFailed? failure;

  /// When it fails; null for as it is opened.
  final int? afterPieces;

  /// What was asked for.
  final List<int> counts = [];
  bool isClosed = false;
  int _left = 0;

  @override
  bool supports(String mimeType) => mimeType == 'video/mp4';

  @override
  Future<ClipSound> open(ClipFile file, {required String mimeType}) async {
    if (failure case final failure? when afterPieces == null) throw failure;
    _left = seconds * sampleRate;
    return this;
  }

  @override
  int get sampleRate => 16000;

  @override
  int get channels => 1;

  @override
  Duration? get duration => null;

  @override
  Future<Float32List> read(int count) async {
    counts.add(count);
    if (failure case final failure? when counts.length > afterPieces!) {
      throw failure;
    }
    final length = count < _left ? count : _left;
    _left -= length;
    return Float32List(length);
  }

  @override
  Future<void> close() async => isClosed = true;
}
