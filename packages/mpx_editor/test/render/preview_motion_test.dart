import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import 'canvas/canvas_harness.dart';
import 'render_fixtures.dart';

EditEntity$Host _entity({
  String id = '1',
  String content = 'duck',
  double x = 40,
  double side = 20,
  bool animated = true,
}) => EditEntity$Host(
  id: EntityId(id),
  placement: EntityPlacement(center: SourcePoint(x, 30)),
  content: HostContentKey(content),
  hint: HostContentHint.sticker,
  baseSize: SourceSize(side, side),
  animated: animated,
);

EditRecipe _recipe(
  List<EditEntity> entities, {
  CutoutPart? cutout,
  GeometryPart? geometry,
}) => RenderFixtures.recipe(
  entities: EntitiesPart(entities),
  cutout: cutout,
  geometry: geometry,
);

const _ms = Duration(milliseconds: 1);

/// A preview on a canvas of 400 x 400, where 80 x 60 is shown 5 times larger.
final class _Shown {
  _Shown._(this.tester, this.contents);

  final WidgetTester tester;
  final Map<String, FakeMovingContent> contents;
  late final EditPreview preview;
  late final EditCanvasController canvas;
  FakeVideoSurface? surface;
  int previewChanges = 0;
  bool _isClosed = false;

  FakeMovingContent get duck => contents['duck']!;

  static Future<_Shown> open(
    WidgetTester tester, {
    EditRecipe? recipe,
    Map<String, FakeMovingContent>? contents,
    bool isVideo = false,
    bool plays = true,
    bool disableAnimations = false,
  }) async {
    final shown = _Shown._(tester, contents ?? {'duck': FakeMovingContent()});
    final content = RenderContent(
      entityPicture: (key, _) async => shown.contents[key.value]?.picture(),
    );
    final first = recipe ?? _recipe([_entity()]);
    if (isVideo) {
      final surface = shown.surface = FakeVideoSurface(
        size: RenderFixtures.size,
        duration: const Duration(seconds: 10),
      );
      addTearDown(surface.release);
      shown.preview = EditPreview.video(
        surface,
        recipe: first,
        maxSide: 80,
        content: content,
        plays: plays,
      );
    } else {
      final image = RenderFixtures.quarters();
      addTearDown(image.dispose);
      shown.preview = (await tester.runAsync(
        () => EditPreview.load(
          EditSource.image(image),
          recipe: first,
          maxSide: 80,
          content: content,
          plays: plays,
        ),
      ))!;
    }
    shown.canvas = EditCanvasController(
      frame: shown.preview.frame,
      policy: EditCanvasPolicy.$Mobile,
    );
    addTearDown(shown.close);
    await shown.show(disableAnimations: disableAnimations);
    shown.preview.addListener(() => shown.previewChanges++);
    return shown;
  }

  /// Leaves the editor.
  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    await tester.pumpWidget(const SizedBox());
    canvas.dispose();
    preview.dispose();
  }

  Future<void> show({bool disableAnimations = false}) async {
    await tester.show(
      EditCanvas(controller: canvas, preview: preview),
      disableAnimations: disableAnimations,
    );
    await pump();
    await pump();
  }

  Future<void> pump([Duration by = Duration.zero]) async {
    await tester.pump(by);
    await tester.idle();
  }

  /// Lets [time] pass at 60 frames a second.
  Future<void> pass(Duration time) async {
    for (var at = Duration.zero; at < time; at += _ms * 16) {
      surface?.advance(_ms * 16);
      await pump(_ms * 16);
    }
    await pump();
  }

  bool get asksForFrames => preview.motion.needsFrames.value;

  /// The number of the frame shown at the picture's middle, or [at].
  Future<int> frame({int x = 200}) async => (await tester.shot()).at(x, 200)[0];
}

void main() {
  for (final isVideo in [false, true]) {
    final over = isVideo ? 'a video' : 'a photo';

    testWidgets('plays over $over, frame by frame, and nothing is built or '
        'told', (tester) async {
      final shown = await _Shown.open(tester, isVideo: isVideo);
      shown.surface
        ?..play()
        ..land();
      await shown.pump();
      expect(await shown.frame(), 0);
      expect(shown.asksForFrames, isTrue);

      final build = tester.widget(find.byType(CustomPaint).last);
      await shown.pass(_ms * 500);
      expect(await shown.frame(), inInclusiveRange(13, 16));
      await shown.pass(_ms * 700);
      expect(await shown.frame(), inInclusiveRange(4, 8));

      expect(shown.previewChanges, 0);
      expect(tester.widget(find.byType(CustomPaint).last), same(build));
      // One after another, and at 30 a second every one.
      final times = [for (final (time, _) in shown.duck.asked) time];
      expect(times.length, inInclusiveRange(32, 37));
      expect(times.toSet().length, greaterThan(28));
    });
  }

  group('over a video it is where the export has it', () {
    // Of the export's times, from the trimmed start: `FrameLoop.frameAt`.
    int exported(Duration at) => FrameLoop(
      size: const MediaDimensions(1, 1),
      period: const Duration(seconds: 1),
      frameRate: 30,
    ).frameAt(at);

    testWidgets('and stands when the video does, asking for nothing', (
      tester,
    ) async {
      final shown = await _Shown.open(tester, isVideo: true);
      await shown.pass(_ms * 300);
      expect(await shown.frame(), 0);
      expect(shown.asksForFrames, isFalse);

      shown.surface!.play();
      await shown.pass(_ms * 320);
      shown.surface!.pause();
      await shown.pump();
      final at = shown.surface!.standingAt.value!;
      expect(await shown.frame(), exported(at));
      expect(exported(at), greaterThan(7));
      expect(shown.asksForFrames, isFalse);
      await shown.pass(_ms * 300);
      expect(await shown.frame(), exported(at));
    });

    testWidgets('at every place a paused video is taken to', (tester) async {
      final shown = await _Shown.open(tester, isVideo: true);
      for (final at in [400, 2200, 2700, 900, 0]) {
        shown.surface!.seekTo(_ms * at);
        await shown.pump();
        await shown.pump();
        final stands = shown.surface!.standingAt.value!;
        expect(await shown.frame(), exported(stands), reason: '$at ms');
      }
    });

    testWidgets('counted from the trimmed start, and nothing is before it', (
      tester,
    ) async {
      final shown = await _Shown.open(tester, isVideo: true);
      final trimmed = _recipe([
        _entity(),
      ]).withVideo(VideoPart(trim: VideoTrim(_ms * 700, _ms * 5000)));
      shown.surface!.seekTo(_ms * 1200);
      await shown.pump();
      expect(await shown.frame(), 6);
      shown.preview.recipe = trimmed;
      await shown.pump();
      expect(
        await shown.frame(),
        exported(shown.surface!.standingAt.value! - _ms * 700),
      );
      shown.surface!.seekTo(_ms * 300);
      await shown.pump();
      expect(await shown.frame(), 0);
    });

    testWidgets('also when a frame came late', (tester) async {
      final shown = await _Shown.open(tester, isVideo: true);
      shown.duck.hold = true;
      shown.surface!.seekTo(_ms * 300);
      await shown.pump();
      shown.surface!.seekTo(_ms * 600);
      await shown.pump();
      shown.duck
        ..hold = false
        ..release();
      await shown.pump();
      await shown.pump();
      expect(await shown.frame(), exported(shown.surface!.standingAt.value!));
    });
  });

  testWidgets('asks for frames no larger than they are seen, nor than the '
      'result has them', (tester) async {
    final shown = await _Shown.open(tester);
    // 20 of 80 pixels, 5 times larger, on a screen of density 1.
    await shown.pass(_ms * 50);
    expect(shown.duck.asked.last.$2, 128);

    shown.preview.motion.pixelRatio = 2;
    await shown.pass(_ms * 50);
    expect(shown.duck.asked.last.$2, 256);

    shown.preview.motion.pixelRatio = 20;
    await shown.pass(_ms * 50);
    expect(shown.duck.asked.last.$2, 512);
  });

  testWidgets('a host at 60 is asked for 30, a slower one for its own', (
    tester,
  ) async {
    final shown = await _Shown.open(
      tester,
      recipe: _recipe([
        _entity(x: 20),
        _entity(id: '2', x: 60, content: 'cat'),
      ]),
      contents: {
        'duck': FakeMovingContent(frameRate: 60),
        'cat': FakeMovingContent(frameRate: 10),
      },
    );
    await shown.pass(_ms * 960);
    expect(shown.contents['duck']!.asked.length, inInclusiveRange(26, 30));
    expect(shown.contents['cat']!.asked.length, inInclusiveRange(9, 11));
  });

  testWidgets('a slow host is never asked for two at a time, and the frame '
      'after a late one is that of its time', (tester) async {
    final shown = await _Shown.open(tester);
    shown.duck.hold = true;
    await shown.pass(_ms * 400);
    expect(shown.duck.waiting, 1);
    expect(shown.duck.asked, hasLength(2));

    shown.duck
      ..hold = false
      ..release();
    await shown.pass(_ms * 32);
    expect(await shown.frame(), greaterThan(10));
    expect(shown.duck.asked.length, lessThan(6));
  });

  group('rests, asking for nothing,', () {
    Future<void> expectRest(_Shown shown) async {
      await shown.pump();
      expect(shown.asksForFrames, isFalse);
      final before = shown.duck.asked.length;
      await shown.pass(_ms * 300);
      expect(shown.duck.asked.length, before);
      expect(shown.tester.hasRunningAnimations, isFalse);
    }

    testWidgets('when nothing in it says it moves', (tester) async {
      await expectRest(
        await _Shown.open(tester, recipe: _recipe([_entity(animated: false)])),
      );
    });

    testWidgets('when what the host gives has one frame', (tester) async {
      await expectRest(
        await _Shown.open(
          tester,
          contents: {'duck': FakeMovingContent(duration: _ms * 10)},
        ),
      );
    });

    testWidgets('when the entity goes, and plays again when it is back', (
      tester,
    ) async {
      final shown = await _Shown.open(tester);
      await shown.pass(_ms * 100);
      shown.preview.recipe = _recipe([]);
      await expectRest(shown);
      shown.preview.recipe = _recipe([_entity()]);
      await shown.pump();
      expect(shown.asksForFrames, isTrue);
    });

    testWidgets('when it is outside the crop', (tester) async {
      final right = GeometryPart(
        center: SourcePoint(70, 30),
        size: SourceSize(20, 20),
      );
      final shown = await _Shown.open(tester);
      shown.preview.recipe = _recipe([_entity(x: 20)], geometry: right);
      await expectRest(shown);
      shown.preview.recipe = _recipe([_entity(x: 70)], geometry: right);
      await shown.pump();
      expect(shown.asksForFrames, isTrue);
    });

    testWidgets('with less motion asked for, on its first frame', (
      tester,
    ) async {
      final shown = await _Shown.open(tester);
      await shown.pass(_ms * 300);
      await shown.show(disableAnimations: true);
      await expectRest(shown);
      expect(await shown.frame(), 0);
      await shown.show();
      await shown.pass(_ms * 100);
      expect(await shown.frame(), greaterThan(0));
    });

    testWidgets('for an item whose result will not move', (tester) async {
      final shown = await _Shown.open(tester, plays: false);
      await expectRest(shown);
      expect(await shown.frame(), 0);
    });

    testWidgets('while a cutout is in it', (tester) async {
      final shown = await _Shown.open(tester);
      await shown.pass(_ms * 200);
      final cutout = CutoutPart(outline: 0.2);
      shown.preview.recipe = _recipe([_entity()], cutout: cutout);
      await expectRest(shown);
      shown.preview.recipe = _recipe([_entity()]);
      await shown.pump();
      expect(shown.asksForFrames, isTrue);
    });

    testWidgets('when its place is hidden', (tester) async {
      final shown = await _Shown.open(tester);
      await tester.show(
        TickerMode(
          enabled: false,
          child: EditCanvas(controller: shown.canvas, preview: shown.preview),
        ),
      );
      await shown.pump();
      final before = shown.duck.asked.length;
      await shown.pass(_ms * 300);
      expect(shown.duck.asked.length, before);
    });
  });

  testWidgets('a frame that fails leaves it standing, told once', (
    tester,
  ) async {
    final recorder = RecordingDiagnostics.install();
    final shown = await _Shown.open(tester);
    await shown.pass(_ms * 200);
    final last = await shown.frame();
    shown.duck.failure = StateError('no frame');
    await shown.pass(_ms * 400);
    expect(
      recorder.events.single,
      isMpxEvent(
        op: EditOp.hostFailed,
        fields: {'what': 'frame'},
        error: isStateError,
      ),
    );
    expect(shown.asksForFrames, isFalse);
    expect(await shown.frame(), closeTo(last, 1));
  });

  test('a seek given up is no reason to let the picture go under the next one, '
      'or to show its frame', () async {
    ui.Image flat(int red) {
      final recorder = ui.PictureRecorder();
      ui.Canvas(
        recorder,
      ).drawColor(ui.Color.fromARGB(255, red, 0, 0), ui.BlendMode.src);
      return recorder.endRecording().toImageSync(8, 8);
    }

    final asked = <Completer<ui.Image>>[];
    var isGone = false;
    final motion = PreviewMotion();
    final picture = motion.play(
      HostPicture.animated(
            duration: _ms * 1000,
            frameRate: 10,
            frameAt: (_, _) {
              expect(isGone, isFalse);
              asked.add(Completer());
              return asked.last.future;
            },
            onDispose: () => isGone = true,
          )
          as HostPicture$Animated,
      flat(0),
    );
    addTearDown(motion.dispose);
    motion.watch(
      () => motion.imageOf(
        picture,
        ui.Canvas(ui.PictureRecorder()),
        const Rect.fromLTWH(0, 0, 8, 8),
      ),
    );

    // An export that was cancelled waits no more, and another one asks.
    final (first, second) = (motion.seek(_ms * 100), motion.seek(_ms * 200));
    final newer = flat(2);
    asked[1].complete(newer);
    await second;
    asked[0].complete(flat(1));
    await first;
    expect(motion.shownOf(picture), same(newer));

    final (third, fourth) = (motion.seek(_ms * 300), motion.seek(_ms * 400));
    picture.dispose();
    asked[2].complete(flat(3));
    await third;
    expect(isGone, isFalse, reason: 'a frame is still being read');
    asked[3].complete(flat(4));
    await fourth;
    expect(isGone, isTrue);
  });

  testWidgets('lets go of the picture once, a frame on its way or not', (
    tester,
  ) async {
    for (final hold in [false, true]) {
      final shown = await _Shown.open(tester);
      shown.duck.hold = hold;
      await shown.pass(_ms * 100);
      expect(shown.duck.open, 1);
      await shown.close();
      shown.duck.release();
      await shown.pump();
      expect(shown.duck.open, 0);
    }
  });
}
