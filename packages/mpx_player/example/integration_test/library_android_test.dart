import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';
import 'package:mpx_player_example/local_media.dart';

import 'muted_backend.dart';

/// The library of an app on an Android phone, looked at and played from as a
/// car does; see the README. No car is there, and nothing is heard.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final songs = [
    for (final id in ['oldest', 'middle', 'newest'])
      PlaybackItem(
        key: PlaybackItemKey('test', id),
        kind: SoundKind.music,
        media: LocalMedia.clip,
        mimeType: 'audio/mp4',
      ),
  ];

  late LocalMedia media;
  late PolicySoundArbiter arbiter;
  late PolicySharedPlayer player;
  late FakePlaybackLibrarySource source;
  late PlaybackLibrary library;
  late NowPlayingPublisher publisher;
  late NowPlayingCover cover;

  setUpAll(() async {
    media = await LocalMedia.start();
    runApp(
      const ColoredBox(
        color: Color(0xFFFFFFFF),
        child: Center(
          child: Text(
            'Playing from a library, muted',
            textDirection: TextDirection.ltr,
            style: TextStyle(color: Color(0xFF000000), fontSize: 20),
          ),
        ),
      ),
    );
    final recorder = PictureRecorder();
    Canvas(recorder).drawPaint(Paint()..color = const Color(0xFF3366CC));
    final image = await recorder.endRecording().toImage(800, 800);
    final file = await image.toByteData(format: ImageByteFormat.png);
    cover = NowPlayingCover.bytes(
      file!.buffer.asUint8List(),
      mimeType: 'image/png',
    );
  });
  tearDownAll(() => media.close());

  setUp(() {
    final sounds = SoundPolicies.of(SoundPlatform.android);
    arbiter = PolicySoundArbiter(
      policy: sounds,
      hands: PlatformSoundHands.forPlatform()!,
    );
    player = PolicySharedPlayer(
      backends: PlayerBackends(
        table: PlayerEngineTable.of(defaultTargetPlatform),
        backends: {PlayerEngineKind.system: MutedBackend(media.backend)},
      ),
      arbiter: arbiter,
      policy: SharedPlayerPolicy.of(SoundPlatform.android),
      routes: sounds.routes,
    );
    source = FakePlaybackLibrarySource({
      '': [
        PlaybackFolder(
          id: 'songs',
          title: 'Songs',
          subtitle: 'Three',
          source: FakePlaybackQueueSource(songs),
        ),
        const PlaybackFolder(id: 'more', title: 'More'),
      ],
    });
    ValueListenable<NowPlayingDetails> detailsOf(PlaybackItem item) =>
        ValueNotifier(
          NowPlayingDetails(
            title: 'The ${item.key.id}',
            performer: 'A band',
            cover: cover,
          ),
        );
    library = PlaybackLibrary(
      source: source,
      detailsOf: detailsOf,
      onPlay: (item, from) =>
          player.play(item, queue: PlaybackSourceQueue(from)),
    );
    publisher = NowPlayingPublisher(
      player: player,
      surface: AndroidNowPlayingSurface(library: library),
      detailsOf: detailsOf,
    );
  });
  tearDown(() async {
    await _Car.leave();
    publisher.dispose();
    library.dispose();
    player.dispose();
    await arbiter.dispose();
  });

  Future<void> plays(String id) async {
    for (var i = 0; i < 200; i++) {
      if (player.music.state.value case PlaybackSlotState$Playing(
        :final item,
      ) when item.key.id == id) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    fail('never: it plays $id; ${player.music.state.value}');
  }

  testWidgets('a car finds the folders and their songs, and plays one', (
    _,
  ) async {
    expect(await _Car.enter(), isNotNull, reason: 'the car may enter');
    final top = await _Car.children(null);
    expect([for (final entry in top) entry['title']], ['Songs', 'More']);
    expect(top.first, containsPair('subtitle', 'Three'));
    expect(top.first, containsPair('isFolder', true));
    expect(top.first, containsPair('isPlayable', false));

    final found = await _Car.children(top.first['id']! as String);
    expect(
      [for (final entry in found) entry['title']],
      ['The newest', 'The middle', 'The oldest'],
    );
    expect(found.first, containsPair('subtitle', 'A band'));
    expect(found.first, containsPair('isFolder', false));
    expect(found.first, containsPair('isPlayable', true));
    expect(found.first, containsPair('hasPicture', true));

    await _Car.play(found[1]['id']! as String);
    await plays('middle');
    // Its folder is what plays on.
    expect(player.music.queue.value?.contains(songs.first.key), isTrue);
  });

  testWidgets('the car and the notification have one session', (_) async {
    expect(await _Car.enter(), isNotNull, reason: 'the car may enter');
    final folder = (await _Car.children(null)).first['id']! as String;
    await _Car.play((await _Car.children(folder)).first['id']! as String);
    await plays('newest');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(await _Car.hasShownSession(), isTrue);
  });

  testWidgets('a library browser gets pages and items, and plays', (_) async {
    expect(await _Car.enter(), isNotNull, reason: 'the car may enter');
    final root = (await _Browser.ask('root'))!.single! as String;
    final top = await _Browser.children(root);
    final folder = top!.first['id']! as String;
    final page = await _Browser.children(folder, page: 1, size: 2);
    expect(page!.single, containsPair('title', 'The oldest'));
    final id = page.single['id']! as String;
    final item = (await _Browser.ask('item', {'id': id}))!.single! as Map;
    expect(item['title'], 'The oldest');
    await _Browser.play(id);
    await plays('oldest');
  });

  testWidgets('offers nothing to resume without the app', (_) async {
    expect(await _Car.enter(), isNotNull, reason: 'the car may enter');
    expect(await _Browser.ask('recentRoot'), isNull);
  });

  testWidgets('tells who looks that the folders are others', (_) async {
    expect(await _Car.enter(), isNotNull, reason: 'the car may enter');
    final root = (await _Browser.ask('root'))!.single! as String;
    await _Browser.ask('subscribe', {'id': root});
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final before = await _Browser.changes();
    source.tree = {'': const []};
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(await _Browser.changes(), greaterThan(before));
    expect(await _Browser.children(root), isEmpty);
  });
}

const MethodChannel _probe = MethodChannel('dev.mpx.library_probe');

/// The system's media browser, which a car's screen uses.
abstract final class _Car {
  static Future<String?> enter() => _probe.invokeMethod<String>('enter');

  static Future<void> leave() => _probe.invokeMethod<void>('leave');

  static Future<List<Map<Object?, Object?>>> children(String? folder) async {
    final found = await _probe.invokeListMethod<Object?>('carChildren', {
      'id': folder,
    });
    expect(found, isNotNull, reason: 'the folder is given');
    return found!.cast();
  }

  static Future<void> play(String id) =>
      _probe.invokeMethod<void>('carPlay', {'id': id});

  static Future<bool> hasShownSession() async =>
      (await _probe.invokeMethod<bool>('isCarSession'))!;
}

/// The media library's own browser.
abstract final class _Browser {
  static Future<List<Object?>?> ask(
    String what, [
    Map<String, Object?>? arguments,
  ]) => _probe.invokeListMethod<Object?>(what, {...?arguments});

  static Future<List<Map<Object?, Object?>>?> children(
    String folder, {
    int page = 0,
    int size = 10,
  }) async => (await ask('children', {
    'id': folder,
    'page': page,
    'size': size,
  }))?.cast();

  static Future<int> changes() async =>
      (await _probe.invokeMethod<int>('changes'))!;

  static Future<void> play(String id) =>
      _probe.invokeMethod<void>('play', {'id': id});
}
