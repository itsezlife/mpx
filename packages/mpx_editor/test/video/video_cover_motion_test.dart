import 'package:flutter/animation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'video_driver.dart';

/// A cover under the play handle: the strip has 10 points for a second.
final class _Cover {
  _Cover({
    VideoEditPolicy policy = VideoEditPolicy.$Desktop,
    VideoCoverTiming timing = _even,
    bool flies = true,
  }) : driver = VideoDriver(
         policy: policy,
         limits: const VideoEditLimits(hasCover: true),
       ) {
    motion = VideoCoverMotion(driver.tools, timing: timing, flies: () => flies);
    addTearDown(motion.dispose);
  }

  // Even, so that a share is a share of the time.
  static const VideoCoverTiming _even = VideoCoverTiming(curve: Curves.linear);

  final VideoDriver driver;
  late final VideoCoverMotion motion;

  void press(double second) => driver.tools.pointerDown(1, driver.xAt(second));
  void moveTo(double second) => driver.tools.pointerMove(1, driver.xAt(second));
  void release() => driver.tools.pointerUp(1);

  /// Lets a frame that was asked for come.
  Future<void> read() async {
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  void pass(int milliseconds) =>
      motion.advance(Duration(milliseconds: milliseconds));

  /// The dot, the bubble and the flight, in hundredths.
  (int, int, int?) get seen => (
    (motion.dot * 100).round(),
    (motion.bubble * 100).round(),
    switch (motion.flight) {
      final share? => (share * 100).round(),
      null => null,
    },
  );
}

void main() {
  test('a press grows the dot and the bubble, a release sends the picture '
      'there, and all of it goes', () async {
    final cover = _Cover();
    expect(cover.seen, (0, 0, null));
    expect(cover.motion.isMoving, isFalse);
    cover.press(10);
    await cover.read();
    expect(cover.motion.isMoving, isTrue);
    cover.pass(250);
    expect(cover.seen, (50, 50, null));
    cover.pass(250);
    expect(cover.seen, (100, 100, null));
    expect(cover.motion.isMoving, isFalse);
    cover
      ..release()
      ..pass(210);
    expect(cover.seen, (58, 0, 50));
    cover.pass(210);
    expect(cover.seen, (16, 100, null));
    cover.pass(599);
    expect(cover.seen, (0, 100, null));
    cover
      ..pass(1)
      ..pass(250);
    expect(cover.seen, (0, 50, null));
    cover.pass(250);
    expect(cover.seen, (0, 0, null));
    expect(cover.motion.isMoving, isFalse);
    expect(cover.motion.frame, isNull);
  });

  test('a press while it goes brings it back from where it is', () async {
    final cover = _Cover()..press(10);
    await cover.read();
    cover
      ..pass(500)
      ..release()
      ..pass(420)
      ..pass(600)
      ..pass(250);
    expect(cover.seen, (0, 50, null));
    cover
      ..press(20)
      ..pass(0);
    expect(cover.seen, (0, 50, null));
    cover.pass(250);
    expect(cover.seen, (50, 75, null));
  });

  test('a press during the flight lets it land, and holds it there', () async {
    final cover = _Cover()..press(10);
    await cover.read();
    cover
      ..pass(500)
      ..release()
      ..pass(210)
      ..press(20)
      ..pass(105);
    expect(cover.seen.$3, 75);
    cover.pass(105);
    expect(cover.seen.$2, 100);
    cover.pass(5000);
    expect(cover.seen, (100, 100, null));
    cover
      ..release()
      ..pass(210);
    expect(cover.seen.$3, 50);
  });

  test('a burst of presses during a flight does not begin it anew', () async {
    final cover = _Cover()..press(10);
    await cover.read();
    cover
      ..pass(500)
      ..release()
      ..pass(210);
    for (var i = 0; i < 3; i++) {
      cover
        ..press(20)
        ..release();
    }
    cover.pass(105);
    expect(cover.seen.$3, 75);
  });

  test('without a place to fly from the bubble stays, then goes', () async {
    final cover = _Cover(flies: false)..press(10);
    await cover.read();
    cover
      ..pass(500)
      ..release()
      ..pass(600);
    expect(cover.seen.$2, 100);
    cover
      ..pass(1)
      ..pass(249);
    expect(cover.seen.$2, 50);
  });

  test('without motion it is there and gone at once, and can be seen in '
      'between', () async {
    final cover = _Cover(timing: const VideoCoverTiming().withoutMotion)
      ..press(10);
    expect(cover.seen, (100, 100, null));
    await cover.read();
    cover.release();
    expect(cover.seen, (0, 100, null));
    cover.pass(599);
    expect(cover.seen, (0, 100, null));
    cover.pass(1);
    expect(cover.seen, (0, 0, null));
  });

  test('frames are read one at a time, and the last place is not left '
      'out', () async {
    final cover = _Cover();
    final reader = cover.driver.surface.frames;
    await cover.read();
    reader.requests.clear();
    reader.hold = true;
    cover.press(10);
    for (var second = 11; second <= 30; second++) {
      cover.moveTo(second.toDouble());
    }
    expect([for (final it in reader.requests) it.position.inSeconds], [10]);
    reader.answerHeld();
    await cover.read();
    expect([for (final it in reader.requests) it.position.inSeconds], [10, 30]);
    reader.answerHeld();
    await cover.read();
    expect(cover.motion.frame!.time, const Duration(seconds: 30));
  });

  test('a frame that cannot be read leaves the choice', () async {
    final cover = _Cover();
    await cover.read();
    cover.driver.surface.frames.failure = const VideoFrameFailed('unreadable');
    cover.press(10);
    await cover.read();
    expect(cover.motion.frame, isNull);
    cover.release();
    expect(cover.driver.value.part!.cover, isA<VideoCover$Frame>());
    expect(cover.seen.$3, isNull);
  });

  group('nothing shows', () {
    for (final (name, act) in <(String, void Function(_Cover))>[
      ('of a trim handle', (it) => it.driver.hold(60, 50)),
      (
        'without a sound',
        (it) => it
          ..driver.tools.toggleMute()
          ..press(10),
      ),
    ]) {
      test(name, () {
        final cover = _Cover();
        act(cover);
        expect(cover.driver.value.phase, isA<VideoEditPhase$Dragging>());
        cover.pass(500);
        expect(cover.seen, (0, 0, null));
      });
    }

    test('where the play handle chooses no cover', () {
      final cover = _Cover(policy: VideoEditPolicy.$IOS)
        ..press(30)
        ..pass(500);
      expect(cover.seen, (0, 0, null));
    });

    test('of a choice a history takes back', () async {
      final cover = _Cover()..press(10);
      await cover.read();
      cover.pass(500);
      cover.driver.tools.restore(null);
      expect(cover.seen, (0, 0, null));
    });
  });
}
