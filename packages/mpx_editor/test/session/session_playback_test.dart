import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../video/video_driver.dart';
import 'session_driver.dart';

/// The columns: a phone's page, a desktop's window, and a video that becomes
/// an avatar.
enum _On {
  android(EditPlatform.android),
  iOS(EditPlatform.iOS),
  macOS(EditPlatform.macOS),
  avatar(EditPlatform.android),
  avatarOnIOS(EditPlatform.iOS);

  const _On(this.platform);

  final EditPlatform platform;

  bool get isAvatar => this == avatar || this == avatarOnIOS;
}

/// What the video did.
enum _Does {
  /// What it did before: it plays or stands, where it was.
  keeps,

  /// It plays, from where it was.
  plays,

  /// It plays from the start of what is kept.
  restarts,

  /// It stands.
  stands,
}

const _tools = {
  EditTool.frame,
  EditTool.adjust,
  EditTool.curves,
  EditTool.brush,
  EditTool.shapes,
  EditTool.text,
  EditTool.stickers,
  EditTool.trim,
  EditTool.mute,
  EditTool.quality,
  EditTool.cover,
};

Duration _s(num seconds) => VideoDriver.at(seconds.toDouble());

/// 10 s to 40 s of a minute are kept, and the playhead is at 20 s.
final class _Video {
  _Video._(this.surface);

  static Future<_Video> open(_On on, {required bool isPlaying}) async {
    final surface = FakeVideoSurface(size: const MediaDimensions(1920, 1080));
    final video = _Video._(surface)
      ..driver = await SessionDriver.open(
        platform: on.platform,
        brief: EditBrief(
          tools: _tools,
          videoLimits: VideoEditLimits(
            hasCover: !on.isAvatar,
            hasAvatarStart: on.isAvatar,
          ),
        ),
        item: EditItem.video(
          surface: surface,
          source: const SourceVideo(
            dimensions: MediaDimensions(1920, 1080),
            duration: Duration(minutes: 1),
            codec: SourceCodec.h264,
            videoBitrate: 8000000,
            frameRate: 25,
            hasAudio: true,
          ),
        ),
      );
    video.tools
      ..moveHandle(VideoHandle.start, _s(10))
      ..moveHandle(VideoHandle.end, _s(40))
      ..layout(VideoDriver.track);
    video.stand(isPlaying: isPlaying);
    return video;
  }

  final FakeVideoSurface surface;
  late final SessionDriver driver;

  EditSession get session => driver.session;
  VideoEditController get tools => session.video!;
  bool get isPlaying => surface.state.value.playing;

  void stand({required bool isPlaying}) {
    isPlaying ? surface.play() : surface.pause();
    surface.seekTo(_s(20));
  }

  void drag(double from, double to) => tools
    ..pointerDown(1, tools.xOf(_s(from))!)
    ..pointerMove(1, tools.xOf(_s(to))!)
    ..pointerUp(1);

  void expectDone(_Does does, {required bool wasPlaying, num at = 20}) {
    expect(isPlaying, switch (does) {
      _Does.keeps => wasPlaying,
      _Does.plays || _Does.restarts => true,
      _Does.stands => false,
    });
    expect(surface.position, _s(does == _Does.restarts ? 10 : at));
  }
}

/// One row: what a trigger does to a video that plays and to one that stands.
void _row(
  String trigger,
  FutureOr<void> Function(_Video video) act, {
  required _Does android,
  required _Does iOS,
  required _Does macOS,
  required _Does avatar,
  _Does? avatarOnIOS,
  FutureOr<void> Function(_Video video)? before,
  num at = 20,
}) {
  for (final (on, does) in [
    (_On.android, android),
    (_On.iOS, iOS),
    (_On.macOS, macOS),
    (_On.avatar, avatar),
    (_On.avatarOnIOS, avatarOnIOS ?? avatar),
  ]) {
    for (final wasPlaying in [true, false]) {
      final state = wasPlaying ? 'playing' : 'paused';
      test('$trigger, $state: ${on.name} ${does.name}', () async {
        final video = await _Video.open(on, isPlaying: wasPlaying);
        if (before != null) {
          await before(video);
          video.stand(isPlaying: wasPlaying);
        }
        await act(video);
        video.expectDone(does, wasPlaying: wasPlaying, at: at);
        if (!wasPlaying) return;
        video.surface.pause();
      });
    }
  }
}

void main() {
  group('playback', () {
    for (final tool in [
      EditTool.frame,
      EditTool.adjust,
      EditTool.curves,
      EditTool.brush,
      EditTool.shapes,
      EditTool.text,
      EditTool.stickers,
    ]) {
      _row(
        'entering ${tool.name}',
        (video) => expect(video.session.enter(tool), isTrue),
        android: _Does.plays,
        iOS: _Does.restarts,
        macOS: _Does.keeps,
        avatar: _Does.plays,
      );
    }
    for (final tool in [EditTool.trim, EditTool.mute, EditTool.cover]) {
      _row(
        'entering ${tool.name}, which lies beside the picture',
        (video) => expect(video.session.enter(tool), isTrue),
        android: _Does.keeps,
        iOS: _Does.keeps,
        macOS: _Does.keeps,
        avatar: _Does.keeps,
      );
    }
    _row(
      'from the timeline into a tool',
      (video) => video.session.enter(EditTool.brush),
      before: (video) => video.session.enter(EditTool.trim),
      android: _Does.plays,
      iOS: _Does.restarts,
      macOS: _Does.keeps,
      avatar: _Does.plays,
    );
    _row(
      'from one tool to another',
      (video) => expect(video.session.enter(EditTool.brush), isTrue),
      before: (video) => video.session.enter(EditTool.frame),
      android: _Does.keeps,
      iOS: _Does.keeps,
      macOS: _Does.keeps,
      avatar: _Does.keeps,
    );
    for (final (name, leave) in [
      ('accepting a tool', (_Video video) => video.session.acceptTool()),
      ('cancelling a tool', (_Video video) => video.session.cancelTool()),
    ]) {
      _row(
        name,
        (video) => expect(leave(video), isTrue),
        before: (video) => video.session.enter(EditTool.frame),
        android: _Does.keeps,
        iOS: _Does.stands,
        macOS: _Does.keeps,
        avatar: _Does.keeps,
      );
    }
    _row(
      'a step taken back in a tool',
      (video) {
        video.session.crop.turn();
        expect(video.session.undo(), isTrue);
      },
      before: (video) => video.session.enter(EditTool.frame),
      android: _Does.keeps,
      iOS: _Does.keeps,
      macOS: _Does.keeps,
      avatar: _Does.keeps,
    );
    _row(
      'the host is asked for content',
      (video) => unawaited(
        video.session.entities.pick(() => Completer<EntityPick?>().future),
      ),
      before: (video) => video.session.enter(EditTool.stickers),
      android: _Does.stands,
      iOS: _Does.keeps,
      macOS: _Does.keeps,
      avatar: _Does.stands,
      avatarOnIOS: _Does.keeps,
    );
    _row(
      'the host gave no content',
      (video) => video.session.entities.pick(() async => null),
      before: (video) => video.session.enter(EditTool.stickers),
      android: _Does.plays,
      iOS: _Does.keeps,
      macOS: _Does.keeps,
      avatar: _Does.plays,
      avatarOnIOS: _Does.keeps,
    );
    _row(
      'an end of what is kept is held',
      (video) => video.tools
        ..pointerDown(1, video.tools.xOf(_s(40))!)
        ..pointerMove(1, video.tools.xOf(_s(30))!),
      android: _Does.stands,
      iOS: _Does.stands,
      macOS: _Does.stands,
      avatar: _Does.stands,
      at: 30,
    );
    _row(
      'an end of what is kept is let go',
      (video) => video.drag(10, 15),
      android: _Does.stands,
      iOS: _Does.stands,
      macOS: _Does.keeps,
      avatar: _Does.plays,
      at: 15,
    );
    _row(
      'the play handle is let go',
      (video) => video.drag(20, 25),
      android: _Does.keeps,
      iOS: _Does.keeps,
      macOS: _Does.keeps,
      avatar: _Does.plays,
      at: 25,
    );
    _row(
      'the quality steps open, one is chosen, and they close',
      (video) => video.tools
        ..openQuality()
        ..selectStep(video.tools.value.quality.steps.first)
        ..closeQuality(),
      android: _Does.stands,
      iOS: _Does.stands,
      macOS: _Does.keeps,
      avatar: _Does.keeps,
    );
    _row(
      'the quality steps open',
      (video) => expect(video.tools.openQuality(), isTrue),
      android: _Does.stands,
      iOS: _Does.stands,
      macOS: _Does.keeps,
      avatar: _Does.keeps,
    );
    _row(
      'another step is chosen in them',
      (video) => video.tools.selectStep(video.tools.value.quality.steps.first),
      before: (video) => video.tools.openQuality(),
      android: _Does.stands,
      iOS: _Does.stands,
      macOS: _Does.keeps,
      avatar: _Does.keeps,
    );
    _row(
      'the picture is there in the chosen quality',
      (video) => video.tools.happened(VideoPlaybackEvent.qualityShown),
      before: (video) => video.tools.openQuality(),
      android: _Does.keeps,
      iOS: _Does.plays,
      macOS: _Does.keeps,
      avatar: _Does.keeps,
    );
    _row(
      'the sound is turned off',
      (video) => video.tools.toggleMute(),
      android: _Does.keeps,
      iOS: _Does.plays,
      macOS: _Does.keeps,
      avatar: _Does.keeps,
    );
    _row(
      'an editor that rests in a tool opens',
      (video) => video.tools.happened(VideoPlaybackEvent.opened),
      android: _Does.keeps,
      iOS: _Does.keeps,
      macOS: _Does.restarts,
      avatar: _Does.keeps,
    );
    for (final (on, does) in [
      (_On.android, _Does.stands),
      (_On.iOS, _Does.stands),
      (_On.macOS, _Does.keeps),
    ]) {
      for (final wasPlaying in [true, false]) {
        test('a cover is chosen, playing $wasPlaying: ${on.name}', () async {
          final video = await _Video.open(on, isPlaying: wasPlaying);
          final picker = video.tools.openCover()!;
          expect(video.isPlaying, isFalse);
          picker
            ..moveTo(_s(30))
            ..confirm();
          video.expectDone(does, wasPlaying: wasPlaying);
        });
      }
    }
  });

  group('the sound inside of a tool', () {
    for (final (on, isSilent) in [
      (_On.android, false),
      (_On.iOS, true),
      (_On.macOS, false),
      (_On.avatar, true),
      (_On.avatarOnIOS, true),
    ]) {
      test('${on.name}: ${isSilent ? 'off' : 'as it was'}', () async {
        final video = await _Video.open(on, isPlaying: true);
        expect(video.surface.muted, isFalse);
        video.session.enter(EditTool.frame);
        expect(video.surface.muted, isSilent);
        // Nothing of it is in what is sent.
        expect(video.tools.value.isMuted, isFalse);
        video.session.crop.turn();
        video.session.undo();
        expect(video.surface.muted, isSilent);
        video.session.acceptTool();
        expect(video.surface.muted, isFalse);
      });

      test('${on.name}: a muted one stays muted', () async {
        final video = await _Video.open(on, isPlaying: true);
        video.tools.toggleMute();
        video.session
          ..enter(EditTool.frame)
          ..cancelTool();
        expect(video.surface.muted, isTrue);
      });
    }
  });

  test('a burst of tools ends as the last command says', () async {
    final video = await _Video.open(_On.android, isPlaying: false);
    for (var i = 0; i < 5; i++) {
      video.session
        ..enter(EditTool.brush)
        ..acceptTool()
        ..enter(EditTool.frame)
        ..cancelTool();
    }
    expect(video.isPlaying, isTrue);
    expect(video.surface.position, _s(20));
  });

  test('a user\'s pause inside of a tool stays after it', () async {
    final video = await _Video.open(_On.android, isPlaying: false);
    video.session.enter(EditTool.brush);
    video.tools.togglePlay();
    video.session.acceptTool();
    expect(video.isPlaying, isFalse);
  });

  test('a tool that is refused plays nothing', () async {
    final video = await _Video.open(_On.android, isPlaying: false);
    video.tools.openCover();
    expect(video.session.enter(EditTool.brush), isFalse);
    expect(video.isPlaying, isFalse);
  });

  for (final on in [_On.android, _On.iOS]) {
    test('${on.name}: a tool closes the quality steps and what shows the '
        'chosen quality, and the video alone plays', () async {
      final video = await _Video.open(on, isPlaying: false);
      final timers = ManualTimers();
      final excerpts = FakeVideoExcerpts();
      final players = <FakeVideoSurface>[];
      final preview = VideoQualityPreview(
        video: video.tools,
        path: '/clip.mp4',
        excerpts: excerpts,
        open: (_) {
          final player = FakeVideoSurface(
            duration: excerpts.last.range.duration,
          );
          players.add(player);
          return QualityPreviewPlayer(
            surface: player,
            release: () async => player.release(),
          );
        },
        startTimer: timers.start,
      );
      addTearDown(preview.dispose);
      video.tools
        ..openQuality()
        ..selectStep(video.tools.value.quality.steps.first);
      preview.begin(
        PreparationEdits(
          recipe: video.driver.recipe,
          settings: video.tools.settingsOver(const ExportSettings()),
          directory: '/edits',
        ),
      );
      // The frame it stands on first, then the excerpt.
      while (excerpts.last.isRunning) {
        excerpts.last.complete();
        await pumpEventQueue();
      }
      timers.elapse(const Duration(seconds: 1));
      expect(preview.value, isA<QualityPreviewPhase$Showing>());

      expect(video.session.enter(EditTool.brush), isTrue);
      expect(preview.value, isNot(isA<QualityPreviewPhase$Showing>()));
      expect(video.tools.value.phase, const VideoEditPhase$Idle());
      expect(video.surface.loop, VideoDriver.trim(10, 40));
      expect(video.isPlaying, isTrue);
      await pumpEventQueue();
      expect(players.every((player) => !player.state.value.playing), isTrue);
      timers.elapse(const Duration(seconds: 1));
      expect(video.isPlaying, isTrue);
      expect(video.surface.loop, VideoDriver.trim(10, 40));
    });
  }
}
