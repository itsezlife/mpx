import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

void main() {
  PlaybackItem song(String id, {String owner = 'here'}) => PlaybackItem(
    key: PlaybackItemKey(owner, id),
    kind: SoundKind.music,
    media: MediaKey.remote(id),
    mimeType: 'audio/mpeg',
    duration: const Duration(minutes: 3),
  );
  final five = [for (var i = 1; i <= 5; i++) song('$i')];
  final songs = FakePlaybackQueueSource(five);
  const cover = NowPlayingCover.file('/cover');
  late FakePlaybackLibrarySource source;
  late PlaybackLibrary library;
  final played = <(PlaybackItem, PlaybackQueueSource)>[];

  setUp(() {
    played.clear();
    songs.requests.clear();
    source = FakePlaybackLibrarySource({
      '': [
        PlaybackFolder(
          id: 'a/b',
          title: 'Songs',
          subtitle: 'Five',
          cover: cover,
          source: songs,
        ),
        const PlaybackFolder(id: 'more', title: 'More'),
      ],
      'more': [
        PlaybackFolder(
          id: 'old',
          title: 'From the oldest on',
          source: songs,
          first: PlaybackEnd.oldest,
        ),
      ],
    });
    library = PlaybackLibrary(
      source: source,
      detailsOf: (item) => ValueNotifier(
        NowPlayingDetails(
          title: 'Song ${item.key.id}',
          performer: 'A band',
          cover: cover,
        ),
      ),
      onPlay: (item, from) => played.add((item, from)),
    );
  });

  Future<List<String>> titles(String? folder, {int page = 0, int size = 50}) =>
      library
          .entries(folder, page: page, size: size)
          .then((entries) => [for (final entry in entries) entry.title]);
  Future<PlaybackLibraryEntry> at(String? folder, int index) async {
    final entries = await library.entries(folder);
    expect(entries.length, greaterThan(index));
    return entries[index];
  }

  test('lists the folders at the top', () async {
    final folder = await at(null, 0);
    expect(folder.title, 'Songs');
    expect(folder.subtitle, 'Five');
    expect(folder.cover, cover);
    expect(folder.isFolder, isTrue);
    expect(await titles(null), ['Songs', 'More']);
    expect(await titles(null, size: 1, page: 1), ['More']);
    expect(await titles(null, size: 1, page: 2), isEmpty);
  });

  test(
    'lists the items of a folder, newest first, as the host calls them',
    () async {
      final folder = await at(null, 0);
      expect(await titles(folder.id), [for (var i = 5; i >= 1; i--) 'Song $i']);
      final item = await at(folder.id, 0);
      expect(item.subtitle, 'A band');
      expect(item.cover, cover);
      expect(item.duration, const Duration(minutes: 3));
      expect(item.isFolder, isFalse);
    },
  );

  test('lists a folder in a folder, from the end it is listed from', () async {
    final more = await at(null, 1);
    final old = await at(more.id, 0);
    expect(old.title, 'From the oldest on');
    expect(await titles(old.id), [for (var i = 1; i <= 5; i++) 'Song $i']);
  });

  test('gives items by page, in any order, and asks for each once', () async {
    final folder = await at(null, 0);
    expect(await titles(folder.id, size: 2), ['Song 5', 'Song 4']);
    expect(await titles(folder.id, size: 2, page: 1), ['Song 3', 'Song 2']);
    expect(songs.requests, hasLength(2));
    expect(await titles(folder.id, size: 2, page: 2), ['Song 1']);
    expect(await titles(folder.id, size: 2, page: 3), isEmpty);
    // Without the pages before it.
    expect(await titles(folder.id, size: 1, page: 3), ['Song 2']);
  });

  test('a page the source gives in parts is whole', () async {
    final folder = await at(null, 0);
    songs.answerNext = PlaybackPage([five.last], isEnd: false);
    expect(await titles(folder.id, size: 3), ['Song 5', 'Song 4', 'Song 3']);
  });

  test('plays an item with the source of its folder', () async {
    final folder = await at(null, 0);
    final item = await at(folder.id, 1);
    expect(library.play(item.id), isTrue);
    expect(played, [(five[3], songs)]);
    expect(library.play(folder.id), isFalse);
    expect(library.play('no such item'), isFalse);
    expect(played, hasLength(1));
  });

  test('knows what it gave by name', () async {
    final folder = await at(null, 0);
    final item = await at(folder.id, 0);
    expect(library.entryOf(folder.id)?.title, 'Songs');
    expect(library.entryOf(item.id)?.title, 'Song 5');
    expect(library.entryOf('no such item'), isNull);
  });

  test('items of one id from two owners are two', () async {
    songs.items = [song('1'), song('1', owner: 'there')];
    addTearDown(() => songs.items = five);
    final folder = await at(null, 0);
    final ids = {for (final e in await library.entries(folder.id)) e.id};
    expect(ids, hasLength(2));
  });

  // A name outlives the app where a car keeps it.
  test('opens a folder by a name it gave before it was made anew', () async {
    final more = await at(null, 1);
    final old = await at(more.id, 0);
    final again = PlaybackLibrary(
      source: source,
      detailsOf: (item) => ValueNotifier(NowPlayingDetails(title: item.key.id)),
      onPlay: (item, from) {},
    );
    expect(await again.entries(old.id), hasLength(5));
    expect(await again.entries('no such folder'), isEmpty);
  });

  test('forgets what it gave once the source has other folders', () async {
    final folder = await at(null, 0);
    final item = await at(folder.id, 0);
    source.tree = {'': const []};
    expect(library.play(item.id), isFalse);
    expect(library.entryOf(item.id), isNull);
    expect(await titles(null), isEmpty);
    expect(await titles(folder.id), isEmpty);
    expect(played, isEmpty);
  });

  test('gives nothing that was asked for before the change', () async {
    final folder = await at(null, 0);
    songs.hold();
    final open = library.entries(folder.id);
    await pumpEventQueue();
    source.tree = {'': const []};
    songs.letGo();
    expect(await open, isEmpty);
  });

  test('hears its source until it is disposed', () {
    expect(source.isHeard, isTrue);
    library.dispose();
    expect(source.isHeard, isFalse);
  });

  test("passes the source's error on", () async {
    source.failNext = Exception('no network');
    await expectLater(library.entries(null), throwsException);
    expect(await titles(null), ['Songs', 'More']);
  });
}
