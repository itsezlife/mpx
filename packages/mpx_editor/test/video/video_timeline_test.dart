import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'video_driver.dart';

void main() {
  group('taking a handle', () {
    VideoHandle? held(VideoDriver driver, double x) {
      if (!driver.tools.pointerDown(1, x)) return null;
      final phase = driver.value.phase as VideoEditPhase$Dragging;
      driver.tools.pointerUp(1);
      return phase.handle;
    }

    // The trim from 10 to 40 s lies from x 200 to 500, the playhead at 350.
    VideoDriver driver() =>
        VideoDriver(part: VideoPart(trim: VideoDriver.trim(10, 40)))
          ..surface.seekTo(VideoDriver.at(25));

    test('16 beside a trim handle, 8 beside the play handle', () {
      expect(held(driver(), 184), VideoHandle.start);
      expect(held(driver(), 183), isNull);
      expect(held(driver(), 216), VideoHandle.start);
      expect(held(driver(), 516), VideoHandle.end);
      expect(held(driver(), 517), isNull);
      expect(held(driver(), 484), VideoHandle.end);
      expect(held(driver(), 358), VideoHandle.play);
    });

    test('a play handle on a trim handle takes the inner side of it', () {
      final atEnd = VideoDriver()..surface.seekTo(VideoDriver.at(60));
      expect(held(atEnd, 700), VideoHandle.end);
      expect(held(atEnd, 699), VideoHandle.play);
      final atStart = VideoDriver();
      expect(held(atStart, 100), VideoHandle.start);
      expect(held(atStart, 101), VideoHandle.play);
    });

    test('a tap inside the range brings the play handle, outside nothing', () {
      final tapped = driver();
      expect(held(tapped, 300), VideoHandle.play);
      expect(tapped.surface.position, VideoDriver.at(20));
      expect(tapped.steps, 0);
      expect(held(tapped, 600), isNull);
    });

    test('a handle keeps its distance to the finger', () {
      final dragged = driver()..drag(10, 20, grip: -10);
      expect(dragged.range, (20, 40));
    });

    test('a second pointer and a command beside a held handle are dropped', () {
      final busy = driver();
      busy.tools
        ..pointerDown(1, 200)
        ..pointerMove(1, 250);
      expect(busy.tools.pointerDown(2, 500), isFalse);
      busy.tools
        ..pointerMove(2, 400)
        ..pointerUp(2)
        ..toggleMute();
      expect(busy.tools.openQuality(), isFalse);
      expect(busy.range, (15, 40));
      expect(busy.value.isMuted, isFalse);
      expect(busy.value.phase, isA<VideoEditPhase$Dragging>());
    });

    test(
      'nothing without a layout, and no trim handle where none is offered',
      () {
        expect(
          VideoDriver(isLaidOut: false).tools.pointerDown(1, 100),
          isFalse,
        );
        final short = VideoDriver(
          policy: VideoEditPolicy.$IOS,
          duration: VideoDriver.at(1.2),
        );
        expect(held(short, 716), isNull);
        expect(held(short, 100), VideoHandle.play);
      },
    );
  });

  group('a drag', () {
    test('holds the video still at the handle, then loops inside the trim', () {
      final driver = VideoDriver(
        policy: VideoEditPolicy.$Desktop.copyWith(seekInterval: Duration.zero),
      )..surface.play();
      driver.hold(60, 40);
      expect(driver.surface.state.value.playing, isFalse);
      expect(driver.surface.position, VideoDriver.at(40));
      expect(driver.surface.loop, isNull);
      expect(driver.tools.playhead, VideoDriver.at(40));

      driver.tools.pointerUp(1);
      expect(driver.surface.loop, VideoDriver.trim(0, 40));
      expect(driver.surface.state.value.playing, isTrue);
      expect(driver.surface.position, Duration.zero);
      driver.surface.advance(const Duration(seconds: 41));
      expect(driver.tools.playhead, VideoDriver.at(1));
    });

    test('leaves a still video still', () {
      final driver = VideoDriver()..drag(60, 40);
      expect(driver.surface.state.value.playing, isFalse);
      expect(driver.surface.position, VideoDriver.at(40));
    });

    test('is one step, told when it ends; a tap on a handle is none', () {
      final driver = VideoDriver()..hold(60, 50);
      driver.tools.pointerMove(1, driver.xAt(40));
      expect(driver.steps, 0);
      expect(driver.value.part!.trim, VideoDriver.trim(0, 40));
      driver.tools.pointerUp(1);
      expect(driver.events, [
        VideoEditEvent$Step(VideoPart(trim: VideoDriver.trim(0, 40))),
      ]);

      driver.drag(40, 40);
      expect(driver.steps, 1);
      driver.drag(40, 60);
      expect(driver.events.last, const VideoEditEvent$Step(null));
    });

    test('shows the last frame at once when the finger leaves', () {
      final driver = VideoDriver(
        policy: VideoEditPolicy.$Android.copyWith(
          seekInterval: const Duration(milliseconds: 100),
        ),
      )..hold(60, 50);
      driver.tools.pointerMove(1, driver.xAt(40));
      expect(driver.surface.seeks, [VideoDriver.at(50)]);
      driver.tools.pointerUp(1);
      expect(driver.surface.seeks.last, VideoDriver.at(40));
      expect(driver.timers.pending, 0);
    });

    test('keeps the play handle inside the trim', () {
      final driver = VideoDriver(
        part: VideoPart(trim: VideoDriver.trim(10, 40)),
      )..surface.seekTo(VideoDriver.at(25));
      driver.drag(25, 55);
      expect(driver.surface.position, VideoDriver.at(40));
      expect(driver.steps, 0);
    });

    test('a key moves a handle as a drag does', () {
      final driver = VideoDriver();
      driver.tools.moveHandle(VideoHandle.start, VideoDriver.at(5));
      expect(driver.range, (5, 60));
      expect(driver.steps, 1);
      expect(driver.value.phase, const VideoEditPhase$Idle());
    });

    test('a strip taken away ends it', () {
      final driver = VideoDriver()..hold(60, 50);
      driver.tools.layout(null);
      expect(driver.value.phase, const VideoEditPhase$Idle());
      expect(driver.steps, 1);
      expect(driver.tools.xOf(Duration.zero), isNull);
    });
  });

  group('the zoom', () {
    const hold = Duration(milliseconds: 250);

    // 600 by 38 is 12 frames of at most 4:3: one frame stands for 5 s.
    test('shows one frame\'s time around the handle, which stays put', () {
      final driver = VideoDriver(policy: VideoEditPolicy.$IOS)..hold(60, 30);
      driver.timers.elapse(hold);
      expect(driver.value.window, VideoDriver.trim(27.5, 32.5));
      expect(driver.xAt(30), 400);

      driver.tools.pointerMove(1, 520);
      expect(driver.range, (0, 31));
      driver.tools.pointerUp(1);
      expect(driver.value.window, VideoDriver.trim(0, 60));
      expect(driver.range, (0, 31));
    });

    test('never leaves the video', () {
      final driver = VideoDriver(policy: VideoEditPolicy.$IOS);
      driver.tools.pointerDown(1, driver.xAt(60));
      driver.timers.elapse(hold);
      expect(driver.value.window, VideoDriver.trim(55, 60));
    });

    test('waits for a finger that moves, not for one that shakes', () {
      final driver = VideoDriver(policy: VideoEditPolicy.$IOS)..hold(60, 40);
      driver.timers.elapse(const Duration(milliseconds: 200));
      driver.tools.pointerMove(1, driver.xAt(40) + 1);
      driver.timers.elapse(const Duration(milliseconds: 50));
      expect(driver.value.isZoomedIn(driver.surface.duration), isTrue);

      final moving = VideoDriver(policy: VideoEditPolicy.$IOS)..hold(60, 40);
      moving.timers.elapse(const Duration(milliseconds: 200));
      moving.tools.pointerMove(1, moving.xAt(39));
      moving.timers.elapse(const Duration(milliseconds: 200));
      expect(moving.value.isZoomedIn(moving.surface.duration), isFalse);
    });
  });

  group('the strip', () {
    test(
      'has as many frames as fit, read near their times and small',
      () async {
        final driver = VideoDriver();
        await pumpEventQueue();
        final strip = driver.tools.strip.value!;
        expect(strip.frames, hasLength(12));
        expect(strip.frames, everyElement(isNotNull));
        final requests = driver.surface.frames.requests;
        expect(requests, hasLength(12));
        expect(requests[1].position, VideoDriver.at(5));
        expect(requests[1].precision, VideoFramePrecision.nearby);
        expect(requests[1].maxSide, 68);
      },
    );

    test('another place of the same height reads nothing again', () async {
      final driver = VideoDriver();
      await pumpEventQueue();
      driver.tools.layout(const Rect.fromLTWH(90, 0, 605, 38));
      await pumpEventQueue();
      expect(driver.surface.frames.requests, hasLength(12));
      driver.tools.layout(const Rect.fromLTWH(90, 0, 300, 38));
      await pumpEventQueue();
      expect(driver.tools.strip.value!.frames, hasLength(6));
    });

    test('zoomed, shows the frames it has until the exact ones come', () async {
      final driver = VideoDriver(policy: VideoEditPolicy.$IOS);
      await pumpEventQueue();
      driver.surface.frames.hold = true;
      driver
        ..hold(60, 30)
        ..timers.elapse(const Duration(milliseconds: 250));
      expect(driver.tools.strip.value!.window, VideoDriver.trim(27.5, 32.5));
      expect(driver.tools.strip.value!.frames, everyElement(isNotNull));
      expect(
        driver.surface.frames.requests.last.precision,
        VideoFramePrecision.exact,
      );
      driver.tools.pointerUp(1);
      expect(driver.surface.frames.requests.last.isDone, isTrue);
      expect(driver.tools.strip.value!.window, VideoDriver.trim(0, 60));
    });

    test('stops at a frame that cannot be read, and says so', () async {
      final driver = VideoDriver(isLaidOut: false);
      driver.surface.frames.failure = const VideoFrameFailed('unreadable');
      driver.tools.layout(VideoDriver.track);
      await pumpEventQueue();
      expect(driver.tools.strip.value!.failure!.code, 'unreadable');
      expect(driver.surface.frames.requests, hasLength(1));
    });

    test('taken away and given back, has its frames and reads none', () async {
      final driver = VideoDriver();
      await pumpEventQueue();
      final frames = driver.tools.strip.value!.frames;
      driver.tools
        ..layout(null)
        ..layout(VideoDriver.track);
      await pumpEventQueue();
      expect(driver.tools.strip.value!.frames, frames);
      expect(frames.first!.debugDisposed, isFalse);
      expect(driver.surface.frames.requests, hasLength(12));
    });

    test('taken away while it reads, reads the rest once it is back', () async {
      final driver = VideoDriver(isLaidOut: false);
      driver.tools.layout(VideoDriver.track);
      final reader = driver.surface.frames;
      while (reader.requests.length < 4) {
        await Future<void>.value();
      }
      driver.tools.layout(null);
      await pumpEventQueue();
      expect(reader.requests, hasLength(4));
      driver.tools.layout(VideoDriver.track);
      await pumpEventQueue();
      expect(driver.tools.strip.value!.frames, everyElement(isNotNull));
      expect(
        [for (final request in reader.requests.skip(4)) request.position],
        [for (var cell = 3; cell < 12; cell++) VideoDriver.at(cell * 5)],
      );
    });

    test('one that could not be read is tried again once it is back', () async {
      final driver = VideoDriver(isLaidOut: false);
      driver.surface.frames.failure = const VideoFrameFailed('unreadable');
      driver.tools.layout(VideoDriver.track);
      await pumpEventQueue();
      driver.surface.frames.failure = null;
      driver.tools
        ..layout(null)
        ..layout(VideoDriver.track);
      await pumpEventQueue();
      expect(driver.tools.strip.value!.failure, isNull);
      expect(driver.tools.strip.value!.frames, everyElement(isNotNull));
    });

    test('taken away, is not kept past its bound', () async {
      final driver = VideoDriver(isLaidOut: false);
      // 2 frames of 5120 x 2880.
      driver.tools.layout(
        const Rect.fromLTWH(0, 0, 5000, 1920),
        pixelRatio: 1.5,
      );
      await pumpEventQueue();
      final frames = driver.tools.strip.value!.frames;
      expect(frames, everyElement(isNotNull));
      driver.tools.layout(null);
      expect(driver.tools.strip.value, isNull);
      expect(frames.first!.debugDisposed, isTrue);
    });

    test('lets the frames it kept go with the tools', () async {
      final driver = VideoDriver();
      await pumpEventQueue();
      final frames = driver.tools.strip.value!.frames;
      driver.tools
        ..layout(null)
        ..dispose();
      expect([
        for (final frame in frames) frame!.debugDisposed,
      ], everyElement(isTrue));
    });

    test('lets every picture go with the tools', () async {
      final driver = VideoDriver();
      await pumpEventQueue();
      final frames = driver.tools.strip.value!.frames;
      driver.tools.dispose();
      expect([
        for (final frame in frames) frame!.debugDisposed,
      ], everyElement(isTrue));
    });
  });
}
