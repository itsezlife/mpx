@TestOn('browser')
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

import 'page_media.dart';
import 'page_session.dart';

/// The shared player of a page over the page's own elements, under the web's
/// policies.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tone = PageMedia.urlOf(PageMedia.tone());

  PolicySharedPlayer open({WebPlayerBackend? page}) {
    final backend =
        page ??
        WebPlayerBackend.inBrowser(
          sourcesOf: (_) => [PageMedia.source(tone, 'audio/wav')],
        )!;
    final sounds = SoundPolicies.of(SoundPlatform.web);
    final arbiter = PolicySoundArbiter(
      policy: sounds,
      hands: WebSoundHands.inBrowser(mayStart: () => true)!,
    );
    final player = PolicySharedPlayer(
      backends: PlayerBackends(
        table: PlayerEngineTable.$Web,
        backends: {PlayerEngineKind.element: backend},
      ),
      arbiter: arbiter,
      policy: SharedPlayerPolicy.of(SoundPlatform.web),
      routes: sounds.routes,
    );
    addTearDown(() async {
      player.dispose();
      backend.dispose();
      await arbiter.dispose();
    });
    return player;
  }

  PlaybackItem item(
    String id, [
    SoundKind kind = SoundKind.voiceMessage,
    String mimeType = 'audio/wav',
  ]) => PlaybackItem(
    key: PlaybackItemKey('test', id),
    kind: kind,
    media: MediaKey.remote(id),
    mimeType: mimeType,
  );

  Future<void> until(String what, bool Function() done) async {
    for (var i = 0; i < 300; i++) {
      if (done()) return;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    fail('never: $what');
  }

  Future<void> moves(PlaybackSlot slot) async {
    final at = slot.position;
    await until(
      '$slot moves',
      () => slot.state.value is PlaybackSlotState$Playing && slot.position > at,
    );
  }

  test('the next of a queue plays on the same element, with no touch between '
      'them', () async {
    final player = open();
    final first = item('first');
    final second = item('second');
    player.play(
      first,
      queue: PlaybackList([first, second]),
      startAt: const Duration(milliseconds: 11500),
    );
    await moves(player.voice);
    final element = PageMedia.elements('audio').single;

    await until('the second', () => player.voice.state.value.item == second);
    await moves(player.voice);
    expect(PageMedia.elements('audio').single, same(element));
    expect(element.paused, isFalse);
  });

  test('a voice has the element after the music, which leaves its '
      'slot', () async {
    final player = open();
    player.play(item('song', SoundKind.music));
    await moves(player.music);
    player.play(item('voice'));
    await moves(player.voice);

    expect(player.music.state.value, isA<PlaybackSlotState$Empty>());
    expect(PageMedia.elements('audio'), hasLength(1));
  });

  test('a voice may be louder than its file', () async {
    final gains = PageMedia.gains();
    final player = open()..setVolume(2);
    player.play(item('voice'));
    await until('the gain is there', () => gains().contains(2));

    player.play(item('song', SoundKind.music));
    await moves(player.music);
    expect(gains(), [1]);
  });

  test('a start the browser refuses is told, and the next touch plays '
      'it', () async {
    final player = open();
    PageMedia.refuseNextPlay();
    player.play(item('voice'));
    await until('it is told', () => player.refusal.value != null);
    expect(player.refusal.value!.problem, PlaybackProblem.activationFailed);

    player.play(item('voice'));
    await moves(player.voice);
    expect(player.refusal.value, isNull);
  });

  test('a pause the browser made by itself is the slot\'s, and play goes on '
      'from there', () async {
    final player = open();
    player.play(item('voice'));
    await moves(player.voice);
    PageMedia.elements('audio').single.pause();
    await until(
      'the slot is paused',
      () => player.voice.state.value is PlaybackSlotState$Paused,
    );

    final at = player.voice.position;
    expect(at, greaterThan(Duration.zero));
    player.voice.play();
    await moves(player.voice);
    expect(player.voice.position, greaterThan(at));
  });

  test('a play the browser made by itself is the slot\'s too', () async {
    final player = open();
    player.play(item('voice'));
    await moves(player.voice);
    player.voice.pause();
    await until(
      'the element stands',
      () => PageMedia.elements('audio').single.paused,
    );

    PageMedia.elements('audio').single.play();
    await moves(player.voice);
    expect(PageMedia.elements('audio').single.paused, isFalse);
  });

  group('in the browser\'s media controls', () {
    late PageSession controls;
    setUp(() => controls = PageSession.open());

    PolicySharedPlayer openShown() {
      final player = open(
        page: WebPlayerBackend.inBrowser(
          sourcesOf: (key) => [
            if (key == const MediaKey.remote('round'))
              PageMedia.source(
                Uri.base.resolve('/files/round.mp4'),
                'video/mp4',
              )
            else
              PageMedia.source(tone, 'audio/wav'),
          ],
        ),
      );
      final publisher = NowPlayingPublisher(
        player: player,
        surface: WebNowPlayingSurface.inBrowser()!,
        detailsOf: (item) =>
            ValueNotifier(NowPlayingDetails(title: item.key.id)),
      );
      addTearDown(publisher.dispose);
      return player;
    }

    Future<void> shows(String title, {required bool isPlaying}) => until(
      '$title, playing: $isPlaying',
      () => switch (controls.read()) {
        final reading? =>
          reading.title == title && reading.isPlaying == isPlaying,
        null => false,
      },
    );

    for (final (kind, mimeType) in [
      (SoundKind.voiceMessage, 'audio/wav'),
      (SoundKind.roundMessage, 'video/mp4'),
      (SoundKind.music, 'audio/wav'),
    ]) {
      test('V-34 ${kind.name}: the whole transport', () async {
        final id = kind == SoundKind.roundMessage ? 'round' : 'item';
        openShown().play(item(id, kind, mimeType));
        await shows(id, isPlaying: true);
        expect(controls.handlers.keys.toSet(), {
          'play',
          'pause',
          'stop',
          'previoustrack',
          'nexttrack',
          'seekto',
          'seekbackward',
          'seekforward',
        });
      });
    }

    test('V-34 their buttons move the player', () async {
      final player = openShown();
      final first = item('first');
      final second = item('second');
      player.play(first, queue: PlaybackList([first, second]));
      await moves(player.voice);
      final element = PageMedia.elements('audio').single;
      await shows('first', isPlaying: true);

      controls.act('pause');
      expect(element.paused, isTrue);
      await shows('first', isPlaying: false);
      controls.act('seekto', seekTime: 1);
      expect(player.voice.position, const Duration(seconds: 1));
      controls.act('seekforward');
      expect(player.voice.position, const Duration(seconds: 11));
      await until('it is told', () => controls.position?.position == 11);
      controls.act('seekbackward');
      expect(player.voice.position, const Duration(seconds: 1));

      controls.act('play');
      await moves(player.voice);
      await shows('first', isPlaying: true);
      controls.act('nexttrack');
      await shows('second', isPlaying: true);
      controls.act('stop');
      await until('nothing is shown', () => controls.read() == null);
      expect(player.voice.state.value, isA<PlaybackSlotState$Empty>());
    });

    test('a pause the browser made by itself is shown', () async {
      final player = openShown()..play(item('voice'));
      await moves(player.voice);
      await shows('voice', isPlaying: true);
      PageMedia.elements('audio').single.pause();
      await shows('voice', isPlaying: false);
    });

    test('of two tabs the one that sounds says so', () async {
      final other = PageTab.open(WebSoundHands.defaultChannel);
      final player = openShown()..play(item('voice'));
      await moves(player.voice);
      await shows('voice', isPlaying: true);
      await until('the other tab hears of it', () => other.heard.isNotEmpty);
      other.say('started');
      await shows('voice', isPlaying: false);
      expect(player.voice.state.value, isA<PlaybackSlotState$Paused>());

      controls.act('play');
      await shows('voice', isPlaying: true);
      await until('the other tab hears again', () => other.heard.length == 2);
    });
  });
}
