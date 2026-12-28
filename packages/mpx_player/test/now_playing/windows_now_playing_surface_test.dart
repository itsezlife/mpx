import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

import 'windows_panel.dart';

/// The surface of Windows, looked at and pressed by another process through the
/// system's list of media sessions.
void main() {
  if (!Platform.isWindows) {
    test('there is none off Windows', () {
      expect(WindowsNowPlayingSurface.open(), isNull);
    });
    return;
  }

  late WindowsPanel panel;
  setUpAll(() async => panel = await WindowsPanel.open());
  tearDownAll(() => panel.close());

  test('the system can be asked', () async {
    expect(await panel.sessions(), isA<List<Object?>>());
    expect(await panel.wakes(), isEmpty);
  });

  WindowsNowPlayingSurface create() {
    final surface = WindowsNowPlayingSurface.open()!;
    addTearDown(surface.dispose);
    return surface;
  }

  group('contract', () {
    NowPlayingSurfaceContract.run(
      () => NowPlayingSurfaceSubject(
        surface: create(),
        read: panel.read,
        press: panel.press,
        wakes: panel.wakes,
      ),
    );
  });

  NowPlayingState$Shown state({
    NowPlayingDetails details = const NowPlayingDetails(title: 'A song'),
    NowPlayingStatus status = NowPlayingStatus.paused,
    Set<NowPlayingControl>? controls,
    Duration position = const Duration(seconds: 20),
    double speed = 1,
    PlaybackRepeat repeat = PlaybackRepeat.off,
    bool isShuffled = false,
  }) => NowPlayingState$Shown(
    item: const PlaybackItem(
      key: PlaybackItemKey('here', 'song'),
      kind: SoundKind.music,
      media: MediaKey.remote('song'),
      mimeType: 'audio/mpeg',
    ),
    details: details,
    status: status,
    controls: controls ?? NowPlayingControl.values.toSet(),
    position: position,
    duration: const Duration(minutes: 3),
    speed: speed,
    repeat: repeat,
    isShuffled: isShuffled,
  );

  bool ignore(NowPlayingCommand command) => true;

  test('shows every part the system has', () async {
    create()
      ..attach(ignore)
      ..show(
        state(
          details: const NowPlayingDetails(
            title: 'Песня 🎵',
            performer: 'A band',
            album: 'An album',
          ),
          status: NowPlayingStatus.playing,
          speed: 1.5,
          repeat: PlaybackRepeat.all,
          isShuffled: true,
        ),
      );
    expect(
      await panel.properties(),
      allOf([
        containsPair('title', 'Песня 🎵'),
        containsPair('artist', 'A band'),
        containsPair('album', 'An album'),
        containsPair('status', 'Playing'),
        containsPair('rate', 1.5),
        containsPair('repeat', 'List'),
        containsPair('shuffled', true),
        // In tenths of a microsecond.
        containsPair('position', 200000000),
        containsPair('end', 1800000000),
      ]),
    );
  });

  test('offers a seek where a policy does', () async {
    final surface = create()
      ..attach(ignore)
      ..show(state());
    expect((await panel.read())!.controls, contains(NowPlayingControl.seek));
    surface.show(state(controls: {NowPlayingControl.playPause}));
    expect((await panel.read())!.controls, {NowPlayingControl.playPause});
    surface.show(state());
    expect((await panel.read())!.controls, contains(NowPlayingControl.seek));
  });

  test('a position asked for moves the player and is read back', () async {
    final player = FakeSharedPlayer();
    final details = ValueNotifier(const NowPlayingDetails(title: 'A song'));
    addTearDown(details.dispose);
    final publisher = NowPlayingPublisher(
      player: player,
      surface: create(),
      detailsOf: (_) => details,
      policy: NowPlayingPolicy.$Windows,
    );
    addTearDown(publisher.dispose);
    player
      ..play(
        const PlaybackItem(
          key: PlaybackItemKey('here', 'song'),
          kind: SoundKind.music,
          media: MediaKey.remote('song'),
          mimeType: 'audio/mpeg',
          duration: Duration(minutes: 3),
        ),
      )
      ..music.pause();
    expect((await panel.read())!.controls, contains(NowPlayingControl.seek));

    const asked = Duration(seconds: 100);
    expect(await panel.press(const NowPlayingCommand.seekTo(asked)), isTrue);
    expect((await panel.read())!.position, asked);
    expect(player.music.position, asked);
  });

  group('a picture', () {
    // One colour, 16 by 16.
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAFklEQVR42mNQaDhAEm'
      'IY1TCqYfhqAACClmAQSAPgaAAAAABJRU5ErkJggg==',
    );

    Future<List<int>?> shown(
      WindowsNowPlayingSurface surface,
      NowPlayingCover? cover,
    ) async {
      surface.show(
        state(
          details: NowPlayingDetails(title: 'A song', cover: cover),
        ),
      );
      final seen = (await panel.properties())!['cover'] as String?;
      return seen == null ? null : base64Decode(seen);
    }

    test('in memory is there, and goes', () async {
      final surface = create()..attach(ignore);
      final cover = NowPlayingCover.bytes(png, mimeType: 'image/png');
      expect(await shown(surface, cover), png);
      // Told once, and there with the next state.
      expect(await shown(surface, cover), png);
      expect(await shown(surface, null), isNull);
    });

    test('in a file is there', () async {
      final folder = Directory.systemTemp.createTempSync('cover');
      addTearDown(() => folder.deleteSync(recursive: true));
      final file = File('${folder.path}/cover.png')..writeAsBytesSync(png);
      final surface = create()..attach(ignore);
      expect(
        await shown(surface, NowPlayingCover.file(file.absolute.path)),
        png,
      );
    });

    test('that is not there leaves the rest shown', () async {
      final surface = create()..attach(ignore);
      expect(
        await shown(surface, const NowPlayingCover.file(r'C:\no')),
        isNull,
      );
      expect((await panel.read())!.title, 'A song');
    });
  });
}
