@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

import 'page_media.dart';
import 'page_session.dart';

/// The page's media session, read and pressed from the browser's side.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('contract', () {
    NowPlayingSurfaceContract.run(() {
      final page = PageSession.open();
      return NowPlayingSurfaceSubject(
        surface: WebNowPlayingSurface.inBrowser()!,
        read: page.read,
        press: page.press,
      );
    });
  });

  late PageSession page;
  late List<NowPlayingCommand> commands;
  setUp(() {
    page = PageSession.open();
    commands = [];
  });

  WebNowPlayingSurface open() {
    final surface = WebNowPlayingSurface.inBrowser()!
      ..attach((command) {
        commands.add(command);
        return true;
      });
    addTearDown(surface.dispose);
    return surface;
  }

  NowPlayingState$Shown state({
    String title = 'A song',
    NowPlayingCover? cover,
    NowPlayingStatus status = NowPlayingStatus.playing,
    Set<NowPlayingControl> controls = const {NowPlayingControl.playPause},
    Duration position = const Duration(seconds: 20),
    Duration? duration = const Duration(minutes: 3),
    double speed = 1,
    Set<NowPlayingWake> wakes = const {},
  }) => NowPlayingState$Shown(
    item: const PlaybackItem(
      key: PlaybackItemKey('here', 'song'),
      kind: SoundKind.music,
      media: MediaKey.remote('song'),
      mimeType: 'audio/mpeg',
    ),
    details: NowPlayingDetails(title: title, cover: cover),
    status: status,
    controls: controls,
    position: position,
    duration: duration,
    speed: speed,
    skipBy: const Duration(seconds: 10),
    wakes: wakes,
  );

  test('a skip the browser names no amount for is the state\'s', () {
    open().show(state(controls: {NowPlayingControl.skip}));
    page
      ..act('seekbackward')
      ..act('seekforward');
    expect(commands, const [
      NowPlayingCommand.skip(Duration(seconds: -10)),
      NowPlayingCommand.skip(Duration(seconds: 10)),
    ]);
  });

  test('tells no position while nobody knows the length', () {
    final surface = open()..show(state());
    expect(page.position, isNotNull);
    expect(() => surface.show(state(duration: null)), returnsNormally);
    expect(page.position, isNull);
    expect(PageSession.session.metadata!.title, 'A song');
  });

  test('a position past the length is the end', () {
    final surface = open();
    expect(
      () => surface.show(state(position: const Duration(minutes: 4))),
      returnsNormally,
    );
    expect(page.position?.position, 180);
  });

  test('keeps the speed of one that stands, and tells an equal state '
      'again', () {
    final paused = state(status: NowPlayingStatus.paused, speed: 1.5);
    final surface = open()..show(paused);
    expect(PageSession.session.playbackState, 'paused');
    expect(page.position!.playbackRate, 1.5);
    final told = page.positions;
    surface.show(paused);
    expect(page.positions, told + 1);
  });

  test('a cover in memory is a picture the browser can load', () async {
    final bytes = Uint8List.fromList([1, 2, 3]);
    open().show(
      state(cover: NowPlayingCover.bytes(bytes, mimeType: 'image/png')),
    );
    final artwork = PageSession.session.metadata!.artwork.toDart;
    expect(artwork, hasLength(1));
    expect(artwork.single.type, 'image/png');
    expect(await PageMedia.read(artwork.single.src), bytes);
  });

  test('a cover by its address is the browser\'s to fetch, a file is '
      'none', () {
    final surface = open()
      ..show(state(cover: NowPlayingCover.uri(Uri.parse('https://a.test/b'))));
    final artwork = PageSession.session.metadata!.artwork.toDart;
    expect([for (final image in artwork) image.src], ['https://a.test/b']);
    surface.show(state(cover: const NowPlayingCover.file('/cover.png')));
    expect(PageSession.session.metadata!.artwork.toDart, isEmpty);
  });

  test('texts and cover go over once, and the cover is let go of after '
      'them', () async {
    final cover = NowPlayingCover.bytes(Uint8List(9), mimeType: 'image/png');
    String shown() => PageSession.session.metadata!.artwork.toDart.single.src;
    Future<bool> isKept(String url) =>
        PageMedia.read(url).then((_) => true, onError: (_) => false);

    final surface = open()..show(state(cover: cover));
    final metadata = PageSession.session.metadata;
    final first = shown();
    surface.show(state(cover: cover, status: NowPlayingStatus.paused));
    expect(PageSession.session.metadata, same(metadata));
    // Another text around the same picture.
    surface.show(state(cover: cover, title: 'Another'));
    expect(PageSession.session.metadata!.title, 'Another');
    expect(shown(), first);
    expect(await isKept(first), isTrue);

    surface.show(
      state(cover: NowPlayingCover.bytes(Uint8List(8), mimeType: 'image/png')),
    );
    final second = shown();
    expect(await isKept(first), isFalse);
    expect(await isKept(second), isTrue);
    surface.dispose();
    expect(await isKept(second), isFalse);
  });

  test('offers what this browser knows', () {
    page.unknown.addAll({'stop', 'seekforward'});
    final surface = open();
    expect(surface.controls, {
      NowPlayingControl.playPause,
      NowPlayingControl.previous,
      NowPlayingControl.next,
      NowPlayingControl.seek,
    });
    expect(() => surface.show(state()), returnsNormally);
    expect(page.handlers.keys, {'play', 'pause'});
  });

  test('the surface made last has the page\'s session', () async {
    final cover = NowPlayingCover.bytes(Uint8List(9), mimeType: 'image/png');
    final first = WebNowPlayingSurface.inBrowser()!
      ..attach((_) => fail('told to the one before'))
      ..show(state(cover: cover, controls: {NowPlayingControl.stop}));
    final blob = PageSession.session.metadata!.artwork.toDart.single.src;
    final second = open();
    expect(page.read(), isNull);
    first.show(state());
    expect(page.read(), isNull);

    second.show(state(title: 'Another'));
    first.dispose();
    expect(page.read()?.title, 'Another');
    page.act('pause');
    expect(commands, const [NowPlayingCommand.pause()]);
    await expectLater(PageMedia.read(blob), throwsA(anything));
  });

  test('keeps the screen on while its state names that', () async {
    final locks = PageLocks.open();
    final surface = open()..show(state(wakes: {NowPlayingWake.screen}));
    await pumpEventQueue();
    expect(locks.held, 1);
    surface.show(state(title: 'Another', wakes: {NowPlayingWake.screen}));
    await pumpEventQueue();
    expect(locks.held, 1);
    surface.show(const NowPlayingState.hidden());
    await pumpEventQueue();
    expect(locks.held, 0);
  });

  test('takes the screen again once the page is seen again', () async {
    final locks = PageLocks.open();
    final surface = open()..show(state(wakes: {NowPlayingWake.screen}));
    await pumpEventQueue();
    locks.hideAndShow();
    await pumpEventQueue();
    expect(locks.held, 1);
    surface.show(state());
    locks.hideAndShow();
    await pumpEventQueue();
    expect(locks.held, 0);
  });

  test('a screen the browser does not keep on is no failure', () async {
    PageLocks.open().refuses = true;
    open().show(state(wakes: {NowPlayingWake.screen}));
    await pumpEventQueue();
    expect(page.read()?.title, 'A song');
  });

  test('one that lost the page\'s session keeps no screen on', () async {
    final locks = PageLocks.open();
    final first = open()..show(state(wakes: {NowPlayingWake.screen}));
    await pumpEventQueue();
    expect(locks.held, 1);
    open();
    await pumpEventQueue();
    expect(locks.held, 0);
    first.dispose();
  });

  test('a browser without media sessions has none', () {
    PageSession.remove();
    expect(WebNowPlayingSurface.inBrowser(), isNull);
  });
}
