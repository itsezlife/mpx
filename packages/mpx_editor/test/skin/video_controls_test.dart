import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../session/session_driver.dart';
import '../shell/surface_driver.dart';
import '../video/video_driver.dart';
import 'skin_driver.dart';
import 'skin_finders.dart';
import 'video_skin_driver.dart';

VideoDriver _video({
  VideoEditLimits limits = const VideoEditLimits(hasCover: true),
  MediaDimensions size = const MediaDimensions(1920, 1080),
  Duration duration = const Duration(seconds: 60),
  bool hasAudio = true,
}) => VideoDriver(
  limits: limits,
  size: size,
  duration: duration,
  hasAudio: hasAudio,
  isLaidOut: false,
);

void main() {
  // What each command makes of the controls. The rest of what the engine does
  // is in its own table.
  testWidgets('what is there: per video and per tool', (tester) async {
    for (final (reason, video, tools, there) in [
      (
        'all of it',
        _video(),
        VideoSkinTester.all,
        {'Mute', 'Cover', 'Quality'},
      ),
      (
        'no sound',
        _video(hasAudio: false),
        VideoSkinTester.all,
        {'Cover', 'Quality'},
      ),
      (
        'too short for a cover',
        _video(duration: const Duration(seconds: 8)),
        VideoSkinTester.all,
        {'Mute', 'Quality'},
      ),
      ('the trim alone', _video(), {EditTool.trim}, <String>{}),
    ]) {
      await tester.openControls(video, tools: tools);
      for (final label in ['Mute', 'Cover', 'Quality']) {
        expect(
          findPress(label),
          there.contains(label) ? findsOneWidget : findsNothing,
          reason: '$reason: $label',
        );
      }
      expect(
        tester.getSize(find.byType(EditorVideoControls)).height,
        const EditorSkin().videoExtent,
        reason: reason,
      );
    }
  });

  testWidgets('controls that come back show the frames at once, new ones fade '
      'in', (tester) async {
    final driver = _video();
    final isThere = ValueNotifier(false);
    addTearDown(isThere.dispose);
    await tester.openControls(
      driver,
      around: (controls) => ValueListenableBuilder(
        valueListenable: isThere,
        builder: (context, value, _) =>
            value ? controls : const SizedBox(width: 390, height: 1),
      ),
    );
    isThere.value = true;
    await tester.pump();
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    expect(driver.tools.strip.value!.frames, everyElement(isNotNull));
    final rect = tester.getRect(find.byType(EditorVideoTrackView));
    // Beside the play handle and the ends.
    final at = Offset(rect.left + rect.width * 0.7, rect.center.dy);
    final fresh = await tester.blueAt(at);
    await tester.settle();
    final whole = await tester.blueAt(at);
    expect(fresh, isNot(whole));

    isThere.value = false;
    await tester.settle();
    isThere.value = true;
    await tester.pump();
    expect(await tester.blueAt(at), whole);
  });

  testWidgets('a handle follows the finger and is one step', (tester) async {
    final driver = _video();
    var scrolled = 0.0;
    await tester.openControls(
      driver,
      around: (controls) => GestureDetector(
        onHorizontalDragUpdate: (details) => scrolled += details.delta.dx,
        child: controls,
      ),
    );
    final at = tester.controlsAt + const Offset(0, 40 + 6 + 19);
    // 0 is 22 from the edge, the end 22 from the other: the handles stand
    // beside the time they cut at.
    const perSecond = (390 - 44) / 60;
    final gesture = await tester.startGesture(at + const Offset(17, 0));
    await gesture.moveBy(const Offset(12 * perSecond, 0));
    await tester.pump();
    expect(
      driver.value.phase,
      const VideoEditPhase$Dragging(VideoHandle.start),
    );
    expect(driver.steps, 0);
    await gesture.up();
    await tester.settle();

    expect(driver.range.$1, closeTo(12, 0.01));
    expect(driver.steps, 1);
    expect(scrolled, 0, reason: 'what is around it does not take the finger');

    // A cancelled finger leaves what it moved.
    final other = await tester.startGesture(at + const Offset(390 - 17, 0));
    await other.moveBy(const Offset(-20 * perSecond, 0));
    await other.cancel();
    await tester.settle();
    expect(driver.range.$2, closeTo(40, 0.01));
    expect(driver.value.phase, const VideoEditPhase$Idle());

    // Beside what is kept there is nothing to hold.
    await tester.tapAt(at + const Offset(40, 0));
    await tester.pump();
    expect(driver.steps, 2);
  });

  testWidgets(
    'the play handle is drawn with every move of the finger, whatever '
    'the player does',
    (tester) async {
      final driver = _video();
      await tester.openControls(driver);
      final track = find.descendant(
        of: find.byType(EditorVideoTrackView),
        matching: find.byType(CustomPaint),
      );
      final at = tester.controlsAt + const Offset(0, 40 + 6 + 19);
      final gesture = await tester.startGesture(at + const Offset(100, 0));
      await tester.pump();
      for (var move = 1; move <= 5; move++) {
        await gesture.moveBy(const Offset(10, 0));
        expect(
          tester.renderObject(track).debugNeedsPaint,
          isTrue,
          reason: 'move $move',
        );
        await tester.pump();
      }
      await gesture.up();
      await tester.settle();
    },
  );

  testWidgets('a tap inside brings the play handle, and it goes on', (
    tester,
  ) async {
    final driver = _video();
    driver.surface.play();
    await tester.openControls(driver);
    await tester.tapAt(tester.controlsAt + const Offset(195, 65));
    await tester.pump();
    expect(VideoDriver.seconds(driver.surface.position), closeTo(30, 0.1));
    expect(driver.surface.state.value.playing, isTrue);
  });

  testWidgets('frames are drawn only while something moves', (tester) async {
    final driver = _video();
    await tester.openControls(driver);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    driver.surface.play();
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
    driver.surface.pause();
    await tester.settle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('the sound: off and on, with a word, and no quality while it is '
      'off', (tester) async {
    final driver = _video();
    final notices = await tester.openControls(driver);
    await tester.tap(findPress('Mute'));
    await tester.settle();
    expect(driver.value.isMuted, isTrue);
    expect(tester.widget<EditorPress>(findPress('Quality')).onPressed, isNull);
    await tester.tap(findPress('Mute'));
    await tester.settle();
    expect(driver.value.isMuted, isFalse);
    expect(notices, const [
      EditNotice$Text('The video goes without sound'),
      EditNotice$Text('The video goes with its sound'),
    ]);
  });

  testWidgets('the quality steps come in place of the timeline, a finger '
      'slides over them and each holds at once', (tester) async {
    final driver = _video();
    await tester.openControls(driver);
    await tester.burstTap('Quality');
    expect(driver.value.phase, const VideoEditPhase$ChoosingQuality());
    expect(findPress('Mute'), findsNothing);
    final steps = driver.value.quality.steps;
    expect(steps, hasLength(4));

    final at = tester.controlsAt + const Offset(0, 75);
    final gesture = await tester.startGesture(at + const Offset(22, 0));
    expect(driver.value.quality.step, steps.first);
    await gesture.moveTo(at + const Offset(368, 0));
    expect(driver.value.quality.step, steps.last);
    await gesture.moveTo(at + const Offset(140, 0));
    await gesture.up();
    expect(driver.value.quality.step, steps[1]);

    await tester.burstTap('Done');
    expect(driver.value.phase, const VideoEditPhase$Idle());
    expect(findPress('Mute').hitTestable(), findsOneWidget);
    expect(driver.value.quality.step, steps[1]);
  });

  testWidgets('a video too small for a choice says so', (tester) async {
    final driver = _video(size: const MediaDimensions(320, 240));
    final notices = await tester.openControls(driver);
    await tester.tap(findPress('Quality'));
    await tester.settle();
    expect(driver.value.phase, const VideoEditPhase$Idle());
    expect(notices, const [
      EditNotice$Text('The video is too small for another quality'),
    ]);
  });

  testWidgets('a cover: the frame under the handle, once however often it is '
      'set', (tester) async {
    final driver = _video();
    await tester.openControls(driver);
    await tester.burstTap('Cover');
    expect(driver.value.phase, const VideoEditPhase$PickingCover());
    expect(findPress('From photos'), findsNothing, reason: 'none to give');

    await tester.tapAt(tester.controlsAt + const Offset(195, 65));
    await tester.pump();
    expect(
      VideoDriver.seconds(driver.tools.coverPicker!.value.time),
      closeTo(30, 0.1),
    );
    await tester.burstTap('Set cover');
    expect(
      driver.value.part!.cover,
      isA<VideoCover$Frame>().having(
        (it) => VideoDriver.seconds(it.time),
        'time',
        closeTo(30, 0.1),
      ),
    );
    expect(driver.steps, 1);

    await tester.tap(findPress('Cover'));
    await tester.settle();
    await tester.burstTap('Cancel');
    expect(driver.steps, 1);
    expect(driver.value.phase, const VideoEditPhase$Idle());
  });

  testWidgets('a cover of the host: asked for once, and nothing without one', (
    tester,
  ) async {
    final driver = _video();
    var asked = 0;
    var answer = Completer<RecipeAssetId?>();
    await tester.openControls(
      driver,
      pickCover: (_) {
        asked++;
        return answer.future;
      },
    );
    await tester.tap(findPress('Cover'));
    await tester.settle();
    await tester.burstTap('From photos');
    expect(asked, 1);
    answer.complete();
    await tester.settle();
    expect(driver.value.phase, const VideoEditPhase$PickingCover());

    answer = Completer()..complete(RecipeAssetId('cover.jpg'));
    await tester.tap(findPress('From photos'));
    await tester.settle();
    expect(
      driver.value.part!.cover,
      VideoCover.image(RecipeAssetId('cover.jpg')),
    );
  });

  testWidgets('what goes is gone before the next comes, and takes no tap', (
    tester,
  ) async {
    final driver = _video();
    await tester.openControls(driver);
    await tester.tap(findPress('Quality'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(findPress('Mute'), findsOneWidget);
    expect(findPress('Mute').hitTestable(), findsNothing);
    // Taken back on its way.
    driver.tools.closeQuality();
    await tester.settle();
    expect(findPress('Mute').hitTestable(), findsOneWidget);
    expect(findPress('Done'), findsNothing);
  });

  testWidgets('without motion everything is there at once', (tester) async {
    final driver = _video();
    await tester.openControls(driver, disableAnimations: true);
    await tester.tap(findPress('Quality'));
    await tester.pump();
    expect(findPress('Done').hitTestable(), findsOneWidget);
  });

  testWidgets('nothing overflows, narrow, with a large text, from right to '
      'left', (tester) async {
    for (final width in [280.0, 320.0, 390.0, 900.0]) {
      for (final text in [1.0, 3.0]) {
        for (final direction in TextDirection.values) {
          final driver = _video();
          await tester.openControls(
            driver,
            width: width,
            text: text,
            direction: direction,
            pickCover: (_) async => null,
          );
          for (final open in [
            () => driver.tools.openQuality(),
            () => driver.tools.openCover() != null,
          ]) {
            expect(open(), isTrue);
            await tester.settle();
            expect(tester.takeException(), isNull);
            driver.tools.closeOpen();
            await tester.settle();
          }
          await tester.pumpWidget(const SizedBox());
        }
      }
    }
  });

  testWidgets('screen readers move the handles', (tester) async {
    final semantics = tester.ensureSemantics();
    final driver = _video();
    await tester.openControls(driver);
    final start = find.semantics.byLabel('Start');
    expect(start, findsOne);
    expect(start.evaluate().single.value, '0:00');
    tester.semantics.performAction(start, SemanticsAction.increase);
    await tester.settle();
    expect(driver.range.$1, 3);
    expect(find.semantics.byLabel('End').evaluate().single.value, '1:00');
    semantics.dispose();
  });

  testWidgets('gone, the controls leave the video and take nothing with them', (
    tester,
  ) async {
    final driver = _video();
    await tester.openControls(driver);
    expect(driver.tools.xOf(Duration.zero), isNotNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(driver.tools.xOf(Duration.zero), isNull);
    // Its maker may be faster than the frame.
    final other = _video();
    await tester.openControls(other);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  group('on a surface of its own', () {
    Future<SurfaceDriver> open(
      WidgetTester tester, {
      VideoEditLimits limits = const VideoEditLimits(hasCover: true),
      double width = 390,
    }) async {
      const size = MediaDimensions(1920, 1080);
      final driver = (await tester.runAsync(
        () async => SurfaceDriver(
          await SessionDriver.open(
            item: EditItem.video(
              surface: FakeVideoSurface(size: size),
              source: const SourceVideo(
                dimensions: size,
                duration: Duration(seconds: 60),
                codec: SourceCodec.h264,
                videoBitrate: 8000000,
                frameRate: 25,
                hasAudio: true,
              ),
            ),
            brief: EditBrief(
              tools: const {
                EditTool.frame,
                EditTool.turn,
                EditTool.brush,
                ...VideoSkinTester.all,
              },
              videoLimits: limits,
            ),
          ),
        ),
      ))!;
      await tester.showSkin(driver, width: width);
      return driver;
    }

    testWidgets('the video tools are the controls, and back closes what is '
        'open in them first', (tester) async {
      final driver = await open(tester);
      final surface = driver.surface;
      final video = surface.session.video!;
      await tester.goInto(driver, EditTool.trim);
      expect(find.byType(EditorVideoControls), findsOneWidget);
      expect(find.textContaining('1280x720, 1:00'), findsOneWidget);

      for (final open in [video.openQuality, () => video.openCover() != null]) {
        expect(open(), isTrue);
        await tester.pumpAndSettle();
        expect(surface.back(), isTrue);
        await tester.pumpAndSettle();
        expect(video.value.phase, const VideoEditPhase$Idle());
        expect(surface.value.tool, EditTool.trim);
      }
      video.moveHandle(VideoHandle.end, const Duration(seconds: 30));
      expect(surface.back(), isTrue);
      await tester.pumpAndSettle();
      expect(surface.value.tool, isNull);
      expect(video.value.part, isNull, reason: 'the tool was cancelled');
    });

    testWidgets('a window that gets another layout under a finger: the handle '
        'stays where it was let go, and the next view works', (tester) async {
      final driver = await open(tester);
      final video = driver.surface.session.video!;
      await tester.goInto(driver, EditTool.trim);
      for (final (from, size) in const [
        (390.0, Size(1000, 780)),
        (1000.0, Size(390, 780)),
      ]) {
        final track = tester.getRect(find.byType(EditorVideoControls));
        expect(track.width, from == 390 ? 390 : 360);
        final before = video.value.range.end;
        final finger = await tester.startGesture(
          Offset(
            track.left + video.xOf(video.value.range.end)! + 4,
            track.top + 65,
          ),
        );
        await finger.moveBy(const Offset(-40, 0));
        final end = video.value.range.end;
        expect(end, lessThan(before));
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(video.value.phase, const VideoEditPhase$Idle());
        await finger.up();
        expect(video.value.range.end, end);
        expect(video.xOf(end), isNotNull);
      }
    });

    testWidgets('a video that would be too large is not finished, and the '
        'surface says so', (tester) async {
      final driver = await open(
        tester,
        limits: const VideoEditLimits(uploadLimit: 1000),
      );
      await tester.tap(findPress('Done'));
      await tester.pump();
      expect(find.text('The video is too large to send'), findsOneWidget);
      expect(driver.surface.isOver, isFalse);
      expect(driver.surface.session.value, isA<EditSessionState$Editing>());
      await tester.pumpAndSettle(const Duration(seconds: 3));
    });
  });
}

extension on WidgetTester {
  // How blue the page is at [at].
  Future<int> blueAt(Offset at) async {
    final page = renderObject<RenderRepaintBoundary>(
      find.byKey(VideoSkinTester.shot),
    );
    final bytes = await runAsync(() async {
      final image = await page.toImage();
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!;
    });
    final width = page.size.width.round();
    return bytes!.getUint8((at.dy.floor() * width + at.dx.floor()) * 4 + 2);
  }

  // A finger that taps three times before a frame comes.
  Future<void> burstTap(String label) async {
    final center = getCenter(findPress(label).hitTestable());
    for (var i = 0; i < 3; i++) {
      await tapAt(center);
    }
    await settle();
  }
}
