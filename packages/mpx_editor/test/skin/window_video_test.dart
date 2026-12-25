import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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

const Set<EditTool> _tools = {
  EditTool.frame,
  EditTool.turn,
  EditTool.mirror,
  EditTool.brush,
  ...VideoSkinTester.all,
};

/// A video in the editor's window.
final class _Window {
  _Window(
    this.tester,
    this.driver,
    this.player, {
    required this.playsAsItOpens,
  });

  static Future<_Window> open(
    WidgetTester tester, {
    double width = 1200,
    double height = 780,
    double text = 1,
    TextDirection direction = TextDirection.ltr,
    MediaDimensions size = const MediaDimensions(1920, 1080),
    Set<EditTool> tools = _tools,
    VideoEditLimits limits = const VideoEditLimits(hasCover: true),
    EditorSkin skin = const EditorSkin(EditorLook.$Desktop),
    CropFrame frame = const CropFrame.free(),
    OutputSpec? hdOutput,
    ValueNotifier<QualityPreviewPhase>? quality,
  }) async {
    final player = FakeVideoSurface(size: size);
    final driver = (await tester.runAsync(
      () async => SurfaceDriver(
        await SessionDriver.open(
          platform: EditPlatform.macOS,
          item: EditItem.video(
            surface: player,
            source: SourceVideo(
              dimensions: size,
              duration: const Duration(seconds: 60),
              codec: SourceCodec.h264,
              videoBitrate: 8000000,
              frameRate: 25,
              hasAudio: true,
            ),
          ),
          brief: EditBrief(
            tools: tools,
            videoLimits: limits,
            frame: frame,
            hdOutput: hdOutput,
          ),
        ),
        policy: EditPolicy.$Desktop,
      ),
    ))!;
    // Nothing would ever settle.
    final wasPlaying = player.state.value.playing;
    player.pause();
    await tester.showSkin(
      driver,
      width: width,
      height: height,
      text: text,
      direction: direction,
      skin: skin,
      policy: (_) => EditPolicy.$Desktop,
      quality: quality,
    );
    return _Window(tester, driver, player, playsAsItOpens: wasPlaying);
  }

  final WidgetTester tester;
  final SurfaceDriver driver;
  final FakeVideoSurface player;

  /// Whether the video played before [open] paused it.
  final bool playsAsItOpens;

  VideoEditController get video => driver.surface.session.video!;
  VideoPart? get part => driver.session.recipe.video;

  Rect get timeline => tester.getRect(find.byType(EditorWindowVideoTimeline));
  Rect get steps => tester.getRect(find.byType(EditorWindowVideoQuality));
  Rect get bar => tester.getRect(find.byType(EditorWindowVideoBar));
  Rect get picture => driver.surface.session.crop.scene.value!.frame;

  /// On the strip, at [seconds] of the minute.
  Offset at(double seconds) => Offset(
    timeline.left + video.xOf(VideoDriver.at(seconds))!,
    timeline.top + 60,
  );

  Future<TestGesture> press(Offset at) =>
      tester.startGesture(at, kind: PointerDeviceKind.mouse);

  Future<void> drag(double from, double to) async {
    final pointer = await press(at(from));
    await pointer.moveTo(at(to));
    await pointer.up();
    await tester.pumpAndSettle();
  }

  (double, double) get range => (
    VideoDriver.seconds(video.value.range.start),
    VideoDriver.seconds(video.value.range.end),
  );

  /// The pixels on screen, as `colorAt` reads them.
  Future<Color Function(Offset)> pixels() async {
    final (data, width) = (await tester.runAsync(() async {
      final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
      final image = await layer.toImage(Offset.zero & tester.view.physicalSize);
      final bytes = await image.toByteData();
      final width = image.width;
      image.dispose();
      return (bytes!, width);
    }))!;
    Color colorAt(Offset at) => _colorAt(data, width, at);
    return colorAt;
  }

  static Color _colorAt(ByteData data, int width, Offset at) {
    final index = (at.dy.floor() * width + at.dx.floor()) * 4;
    return Color.fromARGB(
      data.getUint8(index + 3),
      data.getUint8(index),
      data.getUint8(index + 1),
      data.getUint8(index + 2),
    );
  }
}

void main() {
  for (final width in [420.0, 1200.0]) {
    testWidgets('a window of $width rests in the crop with the timeline and '
        'the steps over the bar', (tester) async {
      final window = await _Window.open(tester, width: width);
      expect(tester.takeException(), isNull);
      expect(window.driver.surface.home, EditTool.frame);
      final wide = width == 420 ? 380.0 : 422.0;
      final left = (width - wide) / 2;
      expect(
        window.bar,
        Rect.fromLTWH(left, 780 - 16 - 48, wide, 48),
        reason: 'the bar',
      );
      expect(
        window.steps,
        Rect.fromLTWH(left, window.bar.top - 12 - 32, wide, 32),
      );
      expect(
        window.timeline,
        Rect.fromLTWH(left, window.steps.top - 6 - 95, wide, 95),
      );
      // As large as the window leaves it, over the timeline.
      expect(
        width == 420
            ? window.picture.width == width - 50
            : window.picture.bottom == window.timeline.top - 15,
        isTrue,
      );
    });
  }

  testWidgets('it plays as it opens, and a pause outlives a tool', (
    tester,
  ) async {
    final window = await _Window.open(tester);
    expect(window.playsAsItOpens, isTrue);
    expect(window.player.muted, isFalse);
    window.driver.surface.enter(EditTool.brush);
    await tester.pumpAndSettle();
    expect(window.player.state.value.playing, isFalse);
    window.driver.surface.accept();
    await tester.pumpAndSettle();
    expect(window.player.state.value.playing, isFalse);
  });

  testWidgets('without a crop it rests in its own tools', (tester) async {
    final window = await _Window.open(
      tester,
      tools: {EditTool.trim, EditTool.quality, EditTool.mute},
    );
    expect(tester.takeException(), isNull);
    expect(window.driver.surface.home, EditTool.trim);
    expect(window.playsAsItOpens, isTrue);
    expect(window.driver.surface.value.isHome, isTrue);
    await window.drag(60, 30);
    expect(window.range, (0.0, 30.0));
    await tester.tapAt(const Offset(600, 200));
    expect(window.player.state.value.playing, isTrue);
    await tester.pump();
    window.player.pause();
    await tester.pumpAndSettle();
  });

  testWidgets('only the controls there are tools for', (tester) async {
    final window = await _Window.open(
      tester,
      tools: {EditTool.frame, EditTool.mute},
    );
    expect(find.byType(EditorWindowVideoTimeline), findsNothing);
    expect(find.byType(EditorWindowVideoQuality), findsNothing);
    expect(findPress('Mute').hitTestable(), findsOneWidget);
    expect(window.bar.bottom, 780 - 16);
  });

  testWidgets('a host\'s button stands before the one that finishes', (
    tester,
  ) async {
    const own = ValueKey('own');
    await _Window.open(
      tester,
      skin: EditorSkin(
        EditorLook.$Desktop,
        EditorEndSlot((_, _) => const SizedBox.square(key: own, dimension: 20)),
      ),
    );
    final button = tester.getRect(find.byKey(own));
    final bar = tester.getRect(find.byType(EditorWindowVideoBar));
    expect(bar.contains(button.center), isTrue);
    expect(button.center.dx, greaterThan(bar.center.dx));
  });

  testWidgets('a photo\'s quality is not offered beside the steps', (
    tester,
  ) async {
    await _Window.open(tester, hdOutput: const OutputSpec());
    expect(find.byType(EditorWindowVideoQuality), findsOneWidget);
    expect(find.byType(EditorPhotoQuality), findsNothing);
  });

  testWidgets(
    'from a drawing it comes back to the timeline, with the frames it '
    'had',
    (tester) async {
      final window = await _Window.open(tester);
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();
      final frames = window.video.strip.value!.frames;
      expect(frames, everyElement(isNotNull));
      final read = window.player.frames.requests.length;
      await tester.goInto(window.driver, EditTool.brush);
      expect(find.byType(EditorWindowVideoTimeline), findsNothing);
      window.driver.surface.accept();
      await tester.pumpAndSettle();
      expect(find.byType(EditorWindowVideoTimeline), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(window.video.strip.value!.frames, frames);
      expect(window.player.frames.requests, hasLength(read));
      await window.drag(60, 30);
      expect(window.range, (0.0, 30.0));
    },
  );

  group('the timeline', () {
    testWidgets('cuts at the ends, and a press beside brings what is kept', (
      tester,
    ) async {
      final window = await _Window.open(tester);
      await window.drag(60, 30);
      expect(window.range, (0.0, 30.0));
      final pointer = await window.press(window.at(50));
      expect(window.range, (30.0, 60.0));
      await pointer.moveTo(window.at(35));
      await pointer.up();
      await tester.pumpAndSettle();
      expect(window.range, (20.0, 50.0));
      expect(window.part!.trim, VideoDriver.trim(20, 50));
      expect(window.part!.cover, isNull);
      window.driver.surface.session.undo();
      expect(window.range, (0.0, 30.0));
    });

    testWidgets('the play handle stays while an end or what is kept is held, '
        'inside what is kept', (tester) async {
      final window = await _Window.open(tester);
      window.player.seekTo(const Duration(seconds: 30));
      await tester.pump();
      // The middle of the play handle, over the strip, where nothing else is.
      Future<bool> stands(double x) async {
        final colorAt = await window.pixels();
        return colorAt(Offset(x, window.timeline.top + 32)) == Colors.white;
      }

      expect(await stands(window.at(30).dx), isTrue);
      final end = await window.press(window.at(60));
      await end.moveTo(window.at(50));
      await tester.pump();
      expect(await stands(window.at(30).dx), isTrue, reason: 'an end is held');
      await end.moveTo(window.at(20));
      await tester.pump();
      expect(await stands(window.at(30).dx), isFalse);
      // Whole inside, against the end.
      expect(await stands(window.at(20).dx - 1.5), isTrue);
      await end.up();
      await tester.pumpAndSettle();

      window.player.seekTo(const Duration(seconds: 10));
      final range = await window.press(window.at(40));
      expect(window.range, (30.0, 50.0));
      await tester.pump();
      expect(await stands(window.at(30).dx + 1.5), isTrue);
      await range.up();
      await tester.pumpAndSettle();
    });

    testWidgets('has a cursor of its own', (tester) async {
      final window = await _Window.open(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: window.at(30));
      await tester.pump();
      MouseCursor? cursor() =>
          RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
      expect(cursor(), SystemMouseCursors.resizeLeftRight);
      await mouse.moveTo(window.steps.center);
      await tester.pump();
      expect(cursor(), SystemMouseCursors.basic);
    });
  });

  group('the cover', () {
    testWidgets('is where the play handle is let go; the dot stands there', (
      tester,
    ) async {
      final window = await _Window.open(tester);
      await window.drag(10, 45);
      expect(window.part!.cover, const VideoCover.frame(Duration(seconds: 45)));
      final colorAt = await window.pixels();
      final dot = Offset(window.at(45).dx, window.timeline.top + 23);
      expect(colorAt(dot), const Color(0xFF66C95B));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('grows a bubble with its picture, into which the picture '
        'flies', (tester) async {
      final window = await _Window.open(tester);
      final pointer = await window.press(window.at(30));
      await tester.runAsync(() async {
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(Duration.zero);
        }
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      final bubble = Rect.fromLTWH(
        window.at(30).dx - 31,
        window.timeline.top - 8 - 62 * 9 / 16,
        62,
        62 * 9 / 16,
      );
      final frame = window.player.frames.colorAt(const Duration(seconds: 30));
      var colorAt = await window.pixels();
      expect(colorAt(bubble.center), frame);
      expect(colorAt(bubble.topLeft + const Offset(1, 1)), Colors.white);

      await pointer.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      colorAt = await window.pixels();
      expect(colorAt(window.picture.center).computeLuminance(), closeTo(1, .1));
      await tester.pump(const Duration(milliseconds: 140));
      colorAt = await window.pixels();
      // On its way: gone from the picture's corner.
      final corner = window.picture.topLeft + const Offset(4, 4);
      expect(colorAt(corner), isNot(frame));
      await tester.pump(const Duration(milliseconds: 400));
      colorAt = await window.pixels();
      expect(colorAt(bubble.center), frame);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      colorAt = await window.pixels();
      expect(colorAt(bubble.center), isNot(frame));
      expect(tester.takeException(), isNull);
    });

    testWidgets('has no dot without the sound', (tester) async {
      final window = await _Window.open(tester);
      await tester.tap(findPress('Mute').hitTestable());
      await tester.pumpAndSettle();
      final colorAt = await window.pixels();
      expect(
        colorAt(Offset(window.at(0).dx, window.timeline.top + 23)),
        isNot(const Color(0xFF66C95B)),
      );
    });
  });

  group('the quality', () {
    testWidgets('has a name to each step, a press and a drag choose', (
      tester,
    ) async {
      final window = await _Window.open(tester);
      final handle = tester.ensureSemantics();
      expect(
        tester.getSemantics(find.bySemanticsLabel('Quality')),
        matchesSemantics(
          label: 'Quality',
          value: '480p',
          increasedValue: '720p',
          decreasedValue: '360p',
          isSlider: true,
          hasEnabledState: true,
          isEnabled: true,
          hasIncreaseAction: true,
          hasDecreaseAction: true,
        ),
      );
      final Rect(:left, :right, :top) = window.steps;
      final pointer = await window.press(Offset(right - 20, top + 6));
      expect(
        window.video.value.quality.step,
        window.video.value.quality.steps.last,
      );
      await pointer.moveTo(Offset(left + 20, top + 6));
      expect(
        window.video.value.quality.step,
        window.video.value.quality.steps.first,
      );
      await pointer.up();
      await tester.pumpAndSettle();
      expect(window.part, isNull);
      handle.dispose();
    });

    testWidgets('is there and still without the sound', (tester) async {
      final window = await _Window.open(tester);
      await tester.tap(findPress('Mute').hitTestable());
      await tester.pumpAndSettle();
      final before = window.video.value.quality.step;
      await tester.tapAt(window.steps.topRight + const Offset(-20, 6));
      expect(window.video.value.quality.step, before);
    });

    testWidgets('keeps its place when a crop leaves nothing to choose', (
      tester,
    ) async {
      final window = await _Window.open(tester);
      final before = window.timeline;
      window.video.setPicture(
        geometry: GeometryPart(
          center: SourcePoint(500, 500),
          size: SourceSize(200, 200),
        ),
      );
      await tester.pumpAndSettle();
      expect(window.timeline, before);
      expect(
        find.descendant(
          of: find.byType(EditorWindowVideoQuality),
          matching: find.byType(CustomPaint),
        ),
        findsNothing,
      );
    });

    testWidgets('is shown in the frame of the crop, not of one under way', (
      tester,
    ) async {
      final quality = ValueNotifier<QualityPreviewPhase>(
        const QualityPreviewPhase$Idle(),
      );
      addTearDown(quality.dispose);
      final window = await _Window.open(tester, quality: quality);
      const excerptKey = Key('excerpt');
      final excerpt = FakeVideoSurface(
        picture: const SizedBox.expand(key: excerptKey),
      );
      quality.value = QualityPreviewPhase$Showing(
        VideoDriver.trim(0, 15),
        excerpt,
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(excerptKey)), window.picture);
      bool isShown() =>
          tester.widget<EditCanvas>(find.byType(EditCanvas)).excerpt!.isShown;
      expect(isShown(), isTrue);
      final pointer = await window.press(
        window.picture.bottomRight - const Offset(2, 2),
      );
      await pointer.moveBy(const Offset(-60, -60));
      await tester.pump();
      expect(isShown(), isFalse);
      await pointer.up();
      await tester.pumpAndSettle();
      expect(isShown(), isTrue);
    });
  });

  group('a click on the picture', () {
    testWidgets('plays and pauses, one for one, and a paused one has a sign', (
      tester,
    ) async {
      final window = await _Window.open(tester);
      final sign = find.descendant(
        of: find.byType(EditorWindowVideoPicture),
        matching: find.byIcon(Icons.play_arrow_rounded),
      );
      expect(tester.getCenter(sign), window.picture.center);
      for (var i = 0; i < 3; i++) {
        await tester.tapAt(
          window.picture.center,
          kind: PointerDeviceKind.mouse,
        );
      }
      await tester.pump();
      expect(window.player.state.value.playing, isTrue);
      expect(sign, findsNothing);
      // A held handle pauses it, the user did not.
      final pointer = await window.press(window.at(30));
      await tester.pump();
      expect(window.player.state.value.playing, isFalse);
      expect(sign, findsNothing);
      await pointer.up();
      await tester.tapAt(window.picture.center);
      await tester.pumpAndSettle();
      expect(window.player.state.value.playing, isFalse);
      expect(sign, findsOneWidget);
    });

    testWidgets('is not a drag, another button, or a press beside it', (
      tester,
    ) async {
      final window = await _Window.open(tester);
      final pointer = await window.press(window.picture.center);
      await pointer.moveBy(const Offset(0, 10));
      await pointer.moveBy(const Offset(0, -10));
      await pointer.up();
      await tester.tapAt(window.picture.center, buttons: kSecondaryButton);
      await tester.tapAt(window.picture.centerLeft - const Offset(20, 0));
      expect(window.player.state.value.playing, isFalse);
      await tester.pumpAndSettle();
    });

    testWidgets('is a button for a screen reader', (tester) async {
      final window = await _Window.open(tester);
      final handle = tester.ensureSemantics();
      tester.semantics.tap(find.semantics.byLabel('Play'));
      expect(window.player.state.value.playing, isTrue);
      await tester.pump();
      expect(find.semantics.byLabel('Pause'), findsOne);
      window.player.pause();
      handle.dispose();
    });
  });

  // The same wishes, once with the phone's controls and once with the
  // window's.
  group('the recipe is the one of the phone:', () {
    Future<(VideoPart?, ExportSettings)> onPhone(
      WidgetTester tester,
      void Function(VideoEditController video) act,
    ) async {
      final driver = VideoDriver(
        policy: VideoEditPolicy.$IOS,
        limits: const VideoEditLimits(hasCover: true),
        isLaidOut: false,
      );
      await tester.openControls(driver);
      act(driver.tools);
      final result = (
        driver.value.part,
        driver.tools.settingsOver(const ExportSettings()),
      );
      await tester.pumpWidget(const SizedBox());
      return result;
    }

    void dragOn(VideoEditController video, double from, double to) => video
      ..pointerDown(9, video.xOf(VideoDriver.at(from))!)
      ..pointerMove(9, video.xOf(VideoDriver.at(to))!)
      ..pointerUp(9);

    for (final (name, onPhoneDo, onWindowDo)
        in <
          (
            String,
            void Function(VideoEditController video),
            Future<void> Function(_Window window),
          )
        >[
          ('nothing', (_) {}, (_) async {}),
          ('the end cut', (it) => dragOn(it, 60, 30), (it) => it.drag(60, 30)),
          ('the start cut', (it) => dragOn(it, 0, 12), (it) => it.drag(0, 12)),
          (
            'the sound off',
            (it) => it.toggleMute(),
            (it) => it.tester.tap(findPress('Mute').hitTestable()),
          ),
          (
            'a cover',
            (it) => it.openCover()!
              ..moveTo(const Duration(seconds: 30))
              ..confirm(),
            (it) => it.drag(10, 30),
          ),
          (
            'a cover that a later cut takes along',
            (it) {
              it.openCover()!
                ..moveTo(const Duration(seconds: 30))
                ..confirm();
              dragOn(it, 60, 20);
            },
            (it) async {
              await it.drag(10, 30);
              await it.drag(60, 20);
            },
          ),
          (
            'the lowest quality',
            (it) {
              it.openQuality();
              it
                ..selectStep(it.value.quality.steps.first)
                ..closeQuality();
            },
            (it) => it.tester.tapAt(it.steps.topLeft + const Offset(20, 6)),
          ),
        ]) {
      testWidgets(name, (tester) async {
        final expected = await onPhone(tester, onPhoneDo);
        final window = await _Window.open(tester);
        await onWindowDo(window);
        await tester.pumpAndSettle();
        expect((
          window.part,
          window.video.settingsOver(const ExportSettings()),
        ), expected);
      });
    }
  });

  testWidgets('with a large text, from right to left, in a small window', (
    tester,
  ) async {
    await _Window.open(
      tester,
      width: 340,
      height: 420,
      text: 2,
      direction: TextDirection.rtl,
      size: const MediaDimensions(1080, 1920),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a value of the look is seen', (tester) async {
    const preset = EditorLook.$Desktop;
    final window = await _Window.open(
      tester,
      skin: EditorSkin(
        preset.copyWith(
          tokens: preset.tokens.copyWith(
            window: preset.tokens.window.copyWith(
              video: preset.tokens.window.video.copyWith(
                barWidth: 600,
                dotColor: const Color(0xFFFF0000),
              ),
            ),
          ),
        ),
      ),
    );
    expect(window.timeline.width, 600);
    final colorAt = await window.pixels();
    expect(
      colorAt(Offset(window.at(0).dx, window.timeline.top + 23)),
      const Color(0xFFFF0000),
    );
  });

  testWidgets('a round frame has a round bubble', (tester) async {
    final window = await _Window.open(
      tester,
      frame: const CropFrame.locked(ratio: 1, shape: CropShape.ellipse()),
    );
    final before = await window.pixels();
    final pointer = await window.press(window.at(30));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    final colorAt = await window.pixels();
    final bubble = Rect.fromLTWH(
      window.at(30).dx - 31,
      window.timeline.top - 70,
      62,
      62,
    );
    final corner = bubble.topLeft + const Offset(1, 1);
    expect(colorAt(corner), before(corner));
    expect(colorAt(bubble.topCenter + const Offset(0, 1)), Colors.white);
    await pointer.up();
    await tester.pumpAndSettle();
  });
}
