@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

import 'page_media.dart';

const _tone = MediaKey.remote('tone');
const _round = MediaKey.remote('round');
const _garbage = MediaKey.remote('garbage');

/// Gives the same bytes for every request, and keeps the requests.
final class _Bytes implements IBytesResolver {
  _Bytes(this.answer);

  final Future<Uint8List> Function() answer;
  final List<BytesRequest> asked = [];

  @override
  Future<Uint8List> resolve(BytesRequest request) {
    asked.add(request);
    return answer();
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late final sources = {
    _tone: PageMedia.source(PageMedia.urlOf(PageMedia.tone()), 'audio/wav'),
    _round: PageMedia.source(Uri.base.resolve('/files/round.mp4'), 'video/mp4'),
    _garbage: PageMedia.source(
      PageMedia.urlOf(Uint8List.fromList(List.filled(4096, 7))),
      'audio/wav',
    ),
  };

  WebPlayerBackend open({
    PlayerSourcesOf? sourcesOf,
    IBytesResolver? bytes,
    OggOpusCodec? codec,
  }) {
    final backend = WebPlayerBackend.inBrowser(
      sourcesOf: sourcesOf ?? (key) => [?sources[key]],
      bytes: bytes,
      codec: codec,
    );
    expect(backend, isNotNull);
    addTearDown(backend!.dispose);
    return backend;
  }

  group('sound alone', () {
    PlayerEngineContract.core(
      () => PlayerEngineHarness(
        backend: open(),
        playable: _tone,
        unplayable: _garbage,
        use: PlayerEngineUse.sound,
        refusePlay: PageMedia.refuseNextPlay,
        settle: () => Future<void>.delayed(const Duration(milliseconds: 20)),
      ),
    );
  });

  group('with a picture', () {
    PlayerEngineContract.run(
      () => PlayerEngineHarness(
        backend: open(),
        playable: _round,
        unplayable: _garbage,
        refusePlay: PageMedia.refuseNextPlay,
        settle: () => Future<void>.delayed(const Duration(milliseconds: 20)),
      ),
    );
  });

  Future<void> until(PlayerEngine engine, bool Function() done) async {
    for (var i = 0; i < 300; i++) {
      if (done()) return;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    fail('never happened: ${engine.state.value} at ${engine.position}');
  }

  Future<PlayerEngine> playing(PlayerBackend backend, {Duration? at}) async {
    final engine = backend.create(_tone, use: PlayerEngineUse.sound)
      ..prepare(startAt: at ?? Duration.zero)
      ..play();
    final from = engine.position;
    await until(engine, () => engine.position > from);
    return engine;
  }

  group('the one element', () {
    test('goes to the engine told to play; the other stands where it was, and '
        'takes it back', () async {
      final backend = open();
      final first = await playing(backend, at: const Duration(seconds: 5));
      final second = await playing(backend);

      expect(PageMedia.elements('audio'), hasLength(1));
      expect(first.state.value.playing, isFalse);
      expect(first.state.value.phase, PlayerPhase.ready);
      final stood = first.position;
      expect(stood, greaterThan(const Duration(seconds: 5)));

      first.play();
      await until(first, () => first.position > stood);
      expect(first.position, lessThan(const Duration(seconds: 7)));
      expect(second.state.value.playing, isFalse);
      expect(PageMedia.elements('audio'), hasLength(1));
    });

    test('is not taken from one that plays by one that prepares', () async {
      final backend = open();
      final first = await playing(backend);
      final second = backend.create(_tone, use: PlayerEngineUse.sound)
        ..prepare();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(first.state.value.playing, isTrue);
      expect(second.state.value.phase, PlayerPhase.preparing);

      first.pause();
      await until(second, () => second.state.value.phase == PlayerPhase.ready);
    });

    test('leaves the page with its backend', () async {
      final backend = open();
      await playing(backend);
      backend.dispose();
      expect(PageMedia.elements('audio'), isEmpty);
    });
  });

  group('a source with request headers', () {
    const headers = {'authorization': 'Bearer of-a-test'};
    List<PlayerSource> secret(MediaKey key) => [
      PlayerSource(
        RangedRequest(
          url: Uri.parse('https://elsewhere.test/voice'),
          cacheKey: const BytesCacheKey('secret'),
          headers: headers,
        ),
        mimeType: 'audio/wav',
      ),
    ];

    test('is fetched whole and played from memory', () async {
      final bytes = _Bytes(() async => PageMedia.tone());
      await playing(open(sourcesOf: secret, bytes: bytes));

      expect(bytes.asked.single.headers, headers);
      expect(bytes.asked.single.cacheKey, const BytesCacheKey('secret'));
      expect(PageMedia.elements('audio').single.src, startsWith('blob:'));
    });

    test('that does not come fails', () async {
      final bytes = _Bytes(() => Future.error(StateError('gone')));
      final engine = open(sourcesOf: secret, bytes: bytes).create(_tone)
        ..prepare();
      await until(engine, () => engine.state.value.phase == PlayerPhase.failed);
      expect('${engine.state.value.error}', contains('gone'));
    });
  });

  group('decoded before the element', () {
    // Two seconds of two channels, too low to hear, each with its own level.
    final voice = FakeOggOpusCodec.fileOf(
      Float32List.fromList([
        for (var i = 0; i < OggOpusCodec.sampleRate * 2; i++) ...[.0005, -.001],
      ]),
      channels: 2,
    );
    List<PlayerSource> ogg(MediaKey key) => [
      PageMedia.source(
        Uri.parse('https://elsewhere.test/voice.ogg'),
        'audio/ogg',
      ),
    ];

    test('a file is played as its samples, on the same element', () async {
      final backend = open(
        sourcesOf: ogg,
        bytes: _Bytes(() async => voice),
        codec: FakeOggOpusCodec(),
      );
      final engine = await playing(backend.decoded);
      expect(engine.state.value.duration, const Duration(seconds: 2));

      final element = PageMedia.elements('audio').single;
      final file = ByteData.sublistView(await PageMedia.read(element.src));
      expect(file.lengthInBytes, 44 + OggOpusCodec.sampleRate * 2 * 2 * 2);
      expect(file.getInt16(44, Endian.little), closeTo(16, 1));
      expect(file.getInt16(46, Endian.little), closeTo(-33, 1));

      backend.create(_tone, use: PlayerEngineUse.sound)
        ..prepare()
        ..play();
      expect(engine.state.value.playing, isFalse);
      expect(PageMedia.elements('audio'), hasLength(1));
    });

    test('fails where there is no codec', () async {
      final engine = open(
        sourcesOf: ogg,
        bytes: _Bytes(() async => voice),
      ).decoded.create(_tone)..prepare();
      await until(engine, () => engine.state.value.phase == PlayerPhase.failed);
      expect('${engine.state.value.error}', contains('unavailable'));
    });
  });

  test('plays the first source of a type the browser knows, also one that '
      'was looked up', () async {
    final unknown = PageMedia.source(
      sources[_garbage]!.request.url,
      'audio/x-nothing',
    );
    await playing(open(sourcesOf: (key) async => [unknown, sources[_tone]!]));

    final engine = open(sourcesOf: (_) => [unknown]).create(_tone)..prepare();
    await until(engine, () => engine.state.value.phase == PlayerPhase.failed);
    expect('${engine.state.value.error}', contains('No source'));
  });

  test('gives no frames, and nothing more once let go', () async {
    final reader = open().openFrames(_round);
    await expectLater(
      reader.frameAt(Duration.zero),
      throwsA(isA<VideoFrameFailed>()),
    );
    reader.release();
    expect(await reader.frameAt(Duration.zero), isNull);
  });

  test('says whether the browser plays Ogg/Opus', () {
    expect(WebPlayerBackend.hasOpus, isTrue);
    final type = globalContext['HTMLMediaElement']! as JSObject;
    final prototype = type['prototype']! as JSObject;
    final canPlay = prototype['canPlayType'];
    addTearDown(() => prototype['canPlayType'] = canPlay);
    prototype['canPlayType'] = ((String type) => '').toJS;
    expect(WebPlayerBackend.hasOpus, isFalse);
  });

  group('a volume above 1', () {
    const voice = PlayerEngineUse(hasPicture: false, loudest: 2);

    test('is made behind the element, for a use that asks for it', () async {
      final gains = PageMedia.gains();
      final backend = open();
      final engine = backend.create(_tone, use: voice)
        ..prepare()
        ..setVolume(1.5)
        ..play();
      expect(engine.state.value.volume, 1.5);
      await until(engine, () => gains().contains(1.5));
      expect(PageMedia.elements('audio').single.volume, 1);

      engine.setVolume(0.5);
      expect(gains(), [1]);
      expect(PageMedia.elements('audio').single.volume, 0.5);
      final at = engine.position;
      await until(engine, () => engine.position > at);
    });

    test('is 1 for any other', () async {
      final gains = PageMedia.gains();
      final engine = await playing(open());
      engine.setVolume(2);
      expect(engine.state.value.volume, 1);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(gains(), isEmpty);
    });

    test('is gone when the element goes on to another engine', () async {
      final gains = PageMedia.gains();
      final backend = open();
      final engine = backend.create(_tone, use: voice)
        ..prepare()
        ..setVolume(2)
        ..play();
      await until(engine, () => gains().contains(2));
      await playing(backend);
      expect(gains(), [1]);
    });
  });

  group('a file of a server that does not let the page read it', () {
    const voice = PlayerEngineUse(hasPicture: false, loudest: 2);
    WebPlayerBackend elsewhere() => open(
      sourcesOf: (key) => [
        if (key == _round)
          PageMedia.source(PageMedia.elsewhere('/files/round.mp4'), 'video/mp4')
        else
          sources[key]!,
      ],
    );

    Future<void> moves(PlayerEngine engine) async {
      final at = engine.position;
      await until(engine, () => engine.position > at);
    }

    test('plays, at 1 at the most', () async {
      final gains = PageMedia.gains();
      final engine = elsewhere().create(_round, use: voice)
        ..prepare()
        ..setVolume(2)
        ..play();
      await moves(engine);
      expect(gains(), isEmpty);
    });

    test('is heard after one that was louder than its file', () async {
      final gains = PageMedia.gains();
      final backend = elsewhere();
      final loud = backend.create(_tone, use: voice)
        ..prepare()
        ..setVolume(2)
        ..play();
      await until(loud, () => gains().contains(2));
      final element = PageMedia.elements('audio').single;

      final engine = backend.create(_round, use: PlayerEngineUse.sound)
        ..prepare()
        ..play();
      await moves(engine);
      // The one before leads through the page, where this file is silent.
      expect(PageMedia.elements('audio').single, isNot(same(element)));
    });

    test('has no picture to show, and fails', () async {
      final engine = elsewhere().create(_round)..prepare();
      await until(engine, () => engine.state.value.phase == PlayerPhase.failed);
    });
  });

  test('pauses as the page is hidden only when it is not to go on', () async {
    final binding = TestWidgetsFlutterBinding.instance;
    void show() => binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    addTearDown(show);
    final backend = open();
    final goesOn = await playing(backend);
    binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(goesOn.state.value.playing, isTrue);

    show();
    final stops =
        backend.create(
            _tone,
            use: const PlayerEngineUse(
              hasPicture: false,
              playsInBackground: false,
            ),
          )
          ..prepare()
          ..play();
    await until(stops, () => stops.position > Duration.zero);
    binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(stops.state.value.playing, isFalse);
  });

  test('tells of a pause that was the browser\'s own', () async {
    final engine = await playing(open());
    PageMedia.elements('audio').single.pause();
    await until(engine, () => !engine.state.value.playing);
    expect(engine.state.value.isRefused, isFalse);
    final at = engine.position;
    engine.play();
    await until(engine, () => engine.position > at);
  });
}
