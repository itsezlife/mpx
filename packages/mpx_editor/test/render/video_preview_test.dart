import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'render_fixtures.dart';

/// Who draws the frame of a video under edit: the surface, whose player has
/// the colours in its effect chain, or the preview over it.
void main() {
  final bright = AdjustPart(values: const {AdjustTool.fade: 0.8});
  final warm = AdjustPart(values: const {AdjustTool.warmth: 0.8});
  const second = Duration(seconds: 1);

  final steps = <String, Future<void> Function(_Video video)>{
    'opened, nothing changed': (video) async {},
    'colours change': (video) => video.adjust(bright),
    'colours change to others': (video) => video.adjust(warm),
    'colours are taken back': (video) => video.adjust(null),
    'the frame is read': (video) => video.read(),
    'plays': (video) => video.run((surface) => surface.play()),
    'pauses': (video) => video.run((surface) => surface.pause()),
    'the picture has the frame': (video) => video.run((surface) {
      surface.land();
    }),
    'a second passes': (video) => video.run((surface) {
      surface.advance(second);
    }),
    'is sought away': (video) => video.run((surface) {
      surface.seekTo(second * 5);
    }),
    'is sought to where it is': (video) => video.run((surface) {
      surface.seekTo(surface.position);
    }),
  };

  // Each row goes on from the one before: what happens, then whether the
  // preview draws the frame.
  const table = <String, List<(String, bool)>>{
    'a video whose colours never changed is the surface alone': [
      ('opened, nothing changed', false),
      ('the picture has the frame', false),
      ('the frame is read', false),
      ('plays', false),
      ('the picture has the frame', false),
      ('pauses', false),
      ('the picture has the frame', false),
      ('the frame is read', false),
    ],
    'the first change is seen at once, the frame being there': [
      ('the picture has the frame', false),
      ('the frame is read', false),
      ('colours change', true),
      ('colours change to others', true),
      ('colours are taken back', true),
    ],
    'a change before the frame is read waits for it': [
      ('the picture has the frame', false),
      ('colours change', false),
      ('the frame is read', true),
    ],
    'the preview covers until the player shows another frame': [
      ('colours change', false),
      ('the picture has the frame', false),
      ('the frame is read', true),
      ('plays', true),
      ('a second passes', true),
      ('the picture has the frame', false),
      ('pauses', false),
      ('the frame is read', false),
      ('the picture has the frame', false),
      ('the frame is read', true),
    ],
    'a pause and a play at once leave it as it was': [
      ('colours change', false),
      ('the picture has the frame', false),
      ('the frame is read', true),
      ('plays', true),
      ('pauses', true),
      ('plays', true),
      ('pauses', true),
      ('the picture has the frame', true),
    ],
    'a seek shows the player from its frame on, then the frame read': [
      ('colours change', false),
      ('the picture has the frame', false),
      ('the frame is read', true),
      ('is sought away', true),
      ('the picture has the frame', false),
      ('the frame is read', true),
      ('is sought to where it is', true),
      ('the picture has the frame', true),
    ],
  };

  for (final MapEntry(key: name, value: rows) in table.entries) {
    test(name, () async {
      final video = await _Video.open();
      for (final (index, (step, covers)) in rows.indexed) {
        await steps[step]!(video);
        expect(await video.covers(), covers, reason: '${index + 1}. $step');
      }
    });
  }

  test('the player gets every change, so that it goes on with it', () async {
    final video = await _Video.open();
    await video.adjust(bright);
    expect(video.chain.adjust.value, bright);
    await video.adjust(warm);
    expect(video.chain.adjust.value, warm);
    await video.adjust(null);
    expect(video.chain.adjust.value, isNull);
  });

  test('a player that had colours before gets them back', () async {
    final surface = _Video.surfaceOf()..effects!.setAdjust(warm);
    final video = await _Video.open(surface: surface);
    expect(video.chain.adjust.value, isNull);
    await video.adjust(bright);

    video.preview.dispose();

    expect(surface.effects!.adjust.value, warm);
  });

  test('it draws the frame that stands, with the colours of the photo '
      'steps', () async {
    final video = await _Video.open();
    video.surface
      ..seekTo(second * 7)
      ..land();
    await video.adjust(bright);
    await video.read();

    final [red, green, blue, alpha] = (await video.shown()).at(40, 30);
    video.surface.frames.hold = false;
    final frame = await video.surface.frames.frameAt(second * 7);
    addTearDown(frame!.dispose);
    final expected = VideoToneParity.expected(
      await PixelImage.read(frame.image),
      bright,
    ).at(0, 0);
    expect(alpha, 255);
    expect(red, closeTo(expected[0], 1));
    expect(green, closeTo(expected[1], 1));
    expect(blue, closeTo(expected[2], 1));
    expect(video.surface.frames.requests.first.maxSide, 80);
  });

  test('quick seeks read the frames that are looked at, not all of them, '
      'and only the last is shown', () async {
    final video = await _Video.open();
    await video.adjust(bright);
    for (var i = 1; i <= 5; i++) {
      video.surface
        ..seekTo(second * i)
        ..land();
    }
    final requests = video.surface.frames.requests;
    expect(requests.take(requests.length - 1).every((r) => r.isDone), isTrue);
    expect(requests.last.position, second * 5);
    expect(requests.last.isDone, isFalse);
    expect(await video.covers(), isFalse);

    await video.read();
    expect(await video.covers(), isTrue);
  });

  testWidgets('looked through without colours, no other frame is read until '
      'the finger rests', (tester) async {
    final surface = _Video.surfaceOf()..open();
    final preview = EditPreview.video(
      surface,
      recipe: RenderFixtures.recipe(),
      maxSide: 80,
    );
    surface.land();
    expect(surface.frames.requests, hasLength(1));
    for (var i = 1; i <= 5; i++) {
      surface
        ..seekTo(second * i)
        ..land();
      await tester.pump(const Duration(milliseconds: 130));
    }
    expect(surface.frames.requests, hasLength(1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(surface.frames.requests, hasLength(2));
    expect(surface.frames.requests.last.position, second * 5);
    preview.dispose();
  });

  test('a frame that cannot be read leaves the player, and says why', () async {
    final video = await _Video.open();
    video.surface.frames.failure = const VideoFrameFailed(
      VideoFrameFailed.unreadable,
    );
    video.surface.land();
    await video.adjust(bright);
    await video.read();

    expect(await video.covers(), isFalse);
    expect(video.preview.failure, isA<VideoFrameFailed>());
    expect(video.preview.isSettled, isTrue);

    // The next frame is another try.
    video.surface.frames.failure = null;
    video.surface
      ..seekTo(second)
      ..land();
    await video.read();
    expect(await video.covers(), isTrue);
    expect(video.preview.failure, isNull);
  });

  test('a player without effects is never read for', () async {
    final surface = FakeVideoSurface(size: RenderFixtures.size);
    final video = await _Video.open(surface: surface);
    surface.land();
    await video.adjust(bright);

    expect(surface.frames.requests, isEmpty);
    expect(await video.covers(), isFalse);
    expect(video.preview.isSettled, isTrue);
  });

  test('what lies over it is drawn the same while it plays, stands and is '
      'covered', () async {
    final video = await _Video.open(
      content: const RenderContent(entityPicture: _square),
    );
    video.preview.recipe = RenderFixtures.recipe(
      entities: EntitiesPart([_sticker]),
    );
    await video.settle();
    expect((await video.shown()).at(40, 30), [255, 0, 255, 255]);
    expect((await video.shown()).at(2, 2), [0, 0, 0, 0]);

    video.surface.land();
    await video.read();
    video.preview.recipe = video.preview.recipe.withAdjust(bright);
    await video.settle();
    expect((await video.shown()).at(40, 30), [255, 0, 255, 255]);
    expect((await video.shown()).at(2, 2).last, 255);
  });

  test('a saved edit is settled once the frame that stands has its '
      'colours', () async {
    final surface = _Video.surfaceOf()
      ..open()
      ..land();
    final preview = EditPreview.video(
      surface,
      recipe: RenderFixtures.recipe(adjust: bright),
      maxSide: 80,
    );
    addTearDown(preview.dispose);
    expect(preview.isSettled, isFalse);

    var heard = 0;
    preview.addListener(() => heard++);
    surface.frames.answerHeld();
    await _until(() => preview.isSettled);

    expect(heard, greaterThan(0));
  });

  test('lets the frames go', () async {
    final video = await _Video.open();
    video.surface.land();
    await video.adjust(bright);
    video.preview.dispose();
    expect(video.surface.frames.requests.single.isDone, isTrue);
    // The surface lives on, without it.
    video.surface
      ..seekTo(second)
      ..land();
    expect(video.surface.frames.requests, hasLength(1));
  });
}

final _sticker = EditEntity$Host(
  id: const EntityId('1'),
  placement: EntityPlacement(center: SourcePoint(40, 30)),
  content: const HostContentKey('square'),
  hint: HostContentHint.sticker,
  baseSize: SourceSize(20, 20),
  animated: false,
);

Future<HostPicture?> _square(HostContentKey key, int maxSide) async =>
    HostPicture.still(
      RenderFixtures.draw(
        const MediaDimensions(10, 10),
        (canvas) =>
            canvas.drawColor(const ui.Color(0xFFFF00FF), ui.BlendMode.src),
      ),
    );

Future<void> _until(bool Function() isSo) async {
  for (var i = 0; i < 200 && !isSo(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(isSo(), isTrue, reason: 'never happened');
}

/// A preview of 80 x 60 over a surface whose picture and frames come when the
/// test says.
final class _Video {
  _Video._(this.surface, this.preview);

  static FakeVideoSurface surfaceOf() =>
      FakeVideoSurface(
          size: RenderFixtures.size,
          autoReady: false,
          effects: FakeVideoEffectChain(),
        )
        ..holdsPicture = true
        ..frames.hold = true;

  static Future<_Video> open({
    FakeVideoSurface? surface,
    RenderContent content = const RenderContent(),
  }) async {
    final video = surface ?? surfaceOf();
    final preview = EditPreview.video(
      video,
      recipe: RenderFixtures.recipe(),
      maxSide: 80,
      content: content,
    );
    addTearDown(video.release);
    video.open();
    return _Video._(video, preview);
  }

  final FakeVideoSurface surface;
  final EditPreview preview;

  FakeVideoEffectChain get chain => surface.effects!;

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 20));

  Future<void> run(void Function(FakeVideoSurface surface) command) async {
    command(surface);
    await settle();
  }

  Future<void> adjust(AdjustPart? adjust) async {
    preview.recipe = preview.recipe.withAdjust(adjust);
    await settle();
  }

  Future<void> read() async {
    // Without colours it is asked for once the picture has stood for a while.
    if (chain.adjust.value == null) {
      await Future<void>.delayed(const Duration(milliseconds: 420));
    }
    surface.frames.answerHeld();
    await settle();
  }

  Future<PixelImage> shown() => RenderFixtures.shown(preview);

  Future<bool> covers() async => (await shown()).at(2, 2).last == 255;
}
