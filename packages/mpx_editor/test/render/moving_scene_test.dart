import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/src/render/motion/motion_layers.dart';
import 'package:mpx_editor/src/render/motion/moving_scene.dart';
import 'package:mpx_editor/testing.dart';

import 'render_fixtures.dart';

EditEntity$Host _entity(
  String content, {
  String? id,
  double x = 40,
  double scale = 1,
  double degrees = 0,
  bool mirrored = false,
  bool animated = true,
  SourceSize? size,
}) => EditEntity$Host(
  id: EntityId(id ?? content),
  placement: EntityPlacement(
    center: SourcePoint(x, 30),
    scale: scale,
    angle: EditAngle.degrees(degrees),
    mirrored: mirrored,
  ),
  content: HostContentKey(content),
  hint: HostContentHint.sticker,
  baseSize: size ?? SourceSize(20, 20),
  animated: animated,
);

/// A text in letters that are squares of 10, whose pictures are squares of 12,
/// all in one line. A picture is a letter in upper case, its content the same.
EditEntity$Text _text(
  String says, {
  String id = 'text',
  SourcePoint? center,
  double scale = 1,
  double degrees = 0,
  bool mirrored = false,
  EntityTextStyle style = EntityTextStyle.plain,
}) => EditEntity$Text(
  id: EntityId(id),
  placement: EntityPlacement(
    center: center ?? SourcePoint(40, 30),
    scale: scale,
    angle: EditAngle.degrees(degrees),
    mirrored: mirrored,
  ),
  text: says,
  style: style,
  color: const EditColor(0xFFFFFFFF),
  typeface: const TypefaceKey('default'),
  align: EntityTextAlign.center,
  size: 1 / 8,
  maxWidth: 1000,
  pictures: [
    for (final (at, letter) in says.split('').indexed)
      if (letter != letter.toLowerCase())
        InlinePicture(start: at, end: at + 1, content: HostContentKey(letter)),
  ],
);

const _length = Duration(seconds: 10);

final class _Export {
  _Export(this.contents)
    : directory = Directory.systemTemp.createTempSync('moving_scene_') {
    addTearDown(() => directory.deleteSync(recursive: true));
  }

  final Map<String, FakeMovingContent> contents;
  final Directory directory;
  final List<double> progress = [];
  int _names = 0;

  Set<String> get files => {
    for (final file in directory.listSync()) file.uri.pathSegments.last,
  };

  Future<MovingScene?> open(
    List<EditEntity> entities, {
    GeometryPart? geometry,
    MotionPolicy policy = MotionPolicy.$Android,
  }) => MovingScene.open(
    RenderFixtures.recipe(entities: EntitiesPart(entities), geometry: geometry),
    content: RenderContent(
      entityPicture: (key, maxSide) async =>
          contents[key.value]?.picture() ??
          HostPicture.still(RenderFixtures.quarters()),
    ),
    policy: policy,
  );

  Future<PlacedLoops> write(
    MovingScene scene, {
    double scale = 10,
    Duration length = _length,
    Map<LoopKey, WrittenLoop> known = const {},
    CancellationToken? cancellation,
  }) => scene.write(
    scale: scale,
    length: length,
    pathFor: () {
      final name = 'loop${_names++}';
      return (RecipeAssetId(name), '${directory.path}/$name');
    },
    known: known,
    onProgress: progress.add,
    cancellation: cancellation,
  );

  FrameLoopFile read(RecipeAssetId name) => FrameLoopFile.read(
    File('${directory.path}/${name.value}').readAsBytesSync(),
  );
}

void main() {
  group('what of it moves', () {
    test('what says so, does, and is seen; nothing is no scene', () async {
      final export = _Export({
        'duck': FakeMovingContent(),
        'brief': FakeMovingContent(duration: const Duration(milliseconds: 5)),
      });
      final half = GeometryPart(
        center: SourcePoint(20, 30),
        size: SourceSize(40, 60),
      );
      for (final (entity, geometry, moves) in [
        (_entity('duck'), null, true),
        (_entity('duck', animated: false), null, false),
        (_entity('a still'), null, false),
        (_entity('brief'), null, false),
        (_entity('duck', x: 60), half, false),
        (_entity('duck', x: 49), half, true),
      ]) {
        final scene = await export.open([entity], geometry: geometry);
        expect(scene != null, moves, reason: '$entity');
        if (scene != null) {
          expect(scene.layers.moving, [MovingPlace.whole(entity)]);
        }
        scene?.dispose();
      }
      expect(export.contents.values.map((content) => content.open), [0, 0]);
    });

    test('the crop turned: its corners count, not its bounds', () async {
      final export = _Export({'duck': FakeMovingContent()});
      // The picture turned clockwise shows the top right and bottom left less.
      GeometryPart turned(double degrees) => GeometryPart(
        center: SourcePoint(40, 30),
        size: SourceSize(60, 6),
        angle: EditAngle.degrees(degrees),
      );
      final entity = EditEntity$Host(
        id: const EntityId('1'),
        placement: EntityPlacement(center: SourcePoint(60, 50)),
        content: const HostContentKey('duck'),
        hint: HostContentHint.sticker,
        baseSize: SourceSize(6, 6),
        animated: true,
      );
      for (final degrees in [45.0, -45.0]) {
        final frame = EditFrame(RenderFixtures.size, turned(degrees));
        final at = frame.toResult(const ui.Offset(60, 50));
        final isSeen = (ui.Offset.zero & frame.size).contains(at);
        final scene = await export.open([entity], geometry: turned(degrees));
        expect(scene != null, isSeen, reason: '$degrees');
        scene?.dispose();
      }
    });

    test('a host that fails fails it, and gets its pictures back', () async {
      final export = _Export({
        'duck': FakeMovingContent(),
        'cat': FakeMovingContent()..failure = StateError('no frame'),
      });
      await expectLater(
        export.open([_entity('duck'), _entity('cat')]),
        throwsA(
          isA<EditRenderFailed>().having(
            (error) => error.code,
            'code',
            EditRenderFailed.missingContent,
          ),
        ),
      );
      expect(export.contents.values.map((content) => content.open), [0, 0]);
    });
  });

  group('writes', () {
    test('every frame of the loop, at the size on the output', () async {
      final export = _Export({'duck': FakeMovingContent()});
      final scene = (await export.open([
        _entity('duck', scale: 1.5, degrees: 30, mirrored: true),
      ]))!;
      final placed = await export.write(scene);
      scene.dispose();

      final overlay = placed.overlays.single;
      expect(overlay.center, SourcePoint(40, 30));
      expect(overlay.size, SourceSize(30, 30));
      expect(overlay.angle, EditAngle.degrees(30));
      expect(overlay.mirrored, isTrue);
      expect(overlay.period, const Duration(seconds: 1));
      expect(overlay.frameRate, 30);

      final file = export.read(overlay.loop);
      expect(file.loop.size, const MediaDimensions(300, 300));
      expect(file.loop.length, 30);
      for (var i = 0; i < 30; i++) {
        expect(file.pixelsOf(i).sublist(0, 4), [i, 0, 128, 255]);
      }
      expect(export.files, {overlay.loop.value});
      expect(export.contents['duck']!.open, 0);
      expect(export.progress.last, 1);
      expect(export.progress, [...export.progress]..sort());
    });

    for (final (name, scale, content, length, side, rate, frames) in [
      ('512 at most', 100.0, FakeMovingContent(), _length, 512, 30, 30),
      (
        '30 a second at most',
        1.0,
        FakeMovingContent(frameRate: 60),
        _length,
        20,
        30,
        30,
      ),
      (
        'the host\'s rate when it is lower',
        1.0,
        FakeMovingContent(frameRate: 12),
        _length,
        20,
        12,
        12,
      ),
      (
        'no more than the output is long',
        1.0,
        FakeMovingContent(duration: const Duration(seconds: 5)),
        const Duration(milliseconds: 700),
        20,
        30,
        21,
      ),
    ]) {
      test(name, () async {
        final export = _Export({'duck': content});
        final scene = (await export.open([_entity('duck')]))!;
        final placed = await export.write(scene, scale: scale, length: length);
        scene.dispose();
        final loop = export.read(placed.overlays.single.loop).loop;
        expect(math.max(loop.size.width, loop.size.height), side);
        expect(loop.frameRate, rate);
        expect(loop.length, frames);
        expect(placed.overlays.single.period, loop.period);
      });
    }

    test('one file for what is there twice, as large as the larger', () async {
      final export = _Export({'duck': FakeMovingContent()});
      final scene = (await export.open([
        _entity('duck', id: 'a', x: 20),
        _entity('duck', id: 'b', x: 60, scale: 2),
      ]))!;
      final placed = await export.write(scene);
      scene.dispose();
      expect(placed.overlays, hasLength(2));
      expect(placed.overlays.map((overlay) => overlay.loop).toSet(), [
        RecipeAssetId('loop0'),
      ]);
      expect(export.files, {'loop0'});
      final size = export.read(RecipeAssetId('loop0')).loop.size;
      expect(size, const MediaDimensions(400, 400));
    });

    test('a picture of another shape than its box keeps its own', () async {
      final export = _Export({'duck': FakeMovingContent(shape: 2)});
      final scene = (await export.open([_entity('duck')]))!;
      final placed = await export.write(scene);
      scene.dispose();
      expect(placed.overlays.single.size, SourceSize(20, 10));
      expect(
        export.read(placed.overlays.single.loop).loop.size,
        const MediaDimensions(200, 100),
      );
    });

    test('nothing again that is there and would be the same', () async {
      final duck = FakeMovingContent();
      final export = _Export({'duck': duck});
      final scene = (await export.open([_entity('duck')]))!;
      final first = await export.write(scene);
      final asked = duck.asked.length;
      final same = await export.write(scene, known: first.loops);
      expect(same.overlays, first.overlays);
      expect(duck.asked.length, asked);
      final larger = await export.write(scene, scale: 20, known: first.loops);
      expect(larger.overlays.single.loop, isNot(first.overlays.single.loop));
      scene.dispose();
    });

    test('never more than two frames at once, none kept', () async {
      final duck = FakeMovingContent()..hold = true;
      final export = _Export({'duck': duck});
      final opening = export.open([_entity('duck')]);
      await _until(() => duck.waiting == 1);
      duck.release();
      final scene = (await opening)!;
      final writing = export.write(scene);
      for (var frame = 0; frame < 30; frame++) {
        await _until(() => duck.asked.length == frame + 2);
        expect(duck.waiting, 1);
        duck.release();
      }
      await writing;
      scene.dispose();
    });
  });

  group('the emoji of a text', () {
    test('lie where their characters are, laid down as the text is', () async {
      final export = _Export({'A': FakeMovingContent()});
      for (final (degrees, scale, mirrored, x, y) in [
        // 'abA' is 32 wide: the middle of its picture is 10 right of its own.
        (0.0, 1.0, false, 50.0, 30.0),
        (0.0, 2.0, false, 60.0, 30.0),
        (0.0, 1.0, true, 30.0, 30.0),
        (90.0, 1.0, false, 40.0, 40.0),
        (90.0, 2.0, true, 40.0, 10.0),
      ]) {
        final reason = '$degrees $scale $mirrored';
        final scene = (await export.open([
          _text('abA', degrees: degrees, scale: scale, mirrored: mirrored),
        ]))!;
        final placed = await export.write(scene);
        scene.dispose();
        final overlay = placed.overlays.single;
        expect(overlay.center.x, closeTo(x, 0.5), reason: reason);
        expect(overlay.center.y, closeTo(y, 0.5), reason: reason);
        expect(overlay.size.width, closeTo(12 * scale, 0.5), reason: reason);
        expect(overlay.angle, EditAngle.degrees(degrees));
        expect(overlay.mirrored, mirrored);
      }
    });

    test('the same many times, and as a sticker, is one file', () async {
      final export = _Export({'A': FakeMovingContent()});
      final scene = (await export.open([
        _text('AbA'),
        _text('A', id: 'other', scale: 2),
        _entity('A'),
      ]))!;
      final placed = await export.write(scene);
      scene.dispose();
      expect(placed.overlays, hasLength(4));
      expect(placed.overlays.map((overlay) => overlay.loop).toSet(), [
        RecipeAssetId('loop0'),
      ]);
      expect(export.files, {'loop0'});
    });

    test('a text of them alone leaves no still; letters, a frame or a still '
        'among them do', () async {
      final export = _Export({'A': FakeMovingContent()});
      for (final (text, leaves) in [
        (_text('A A'), false),
        (_text('Ab'), true),
        (_text('AB'), true),
        (_text('A', style: EntityTextStyle.filled), true),
      ]) {
        final scene = (await export.open([text]))!;
        expect(scene.layers.below, [if (leaves) text], reason: text.text);
        scene.dispose();
      }
    });

    test('one outside the crop does not move; without one that does there is '
        'nothing', () async {
      final export = _Export({'A': FakeMovingContent()});
      GeometryPart from(double x) =>
          GeometryPart(center: SourcePoint(x, 30), size: SourceSize(10, 60));
      // 'Abc' has its picture at the left, 24 to 36.
      expect(await export.open([_text('Abc')], geometry: from(50)), isNull);
      final scene = await export.open([_text('Abc')], geometry: from(35));
      expect(scene, isNotNull);
      scene!.dispose();
      expect(await export.open([_text('aB')]), isNull);
      expect(export.contents['A']!.open, 0);
    });

    test('many different ones stay within the limit together', () async {
      final random = math.Random(3);
      final letters = 'ABCDEFGH'.split('');
      final export = _Export({
        for (final letter in letters)
          letter: FakeMovingContent(
            paint: (canvas, size, _) {
              for (var i = 0; i < size.width * size.height / 2; i++) {
                canvas.drawRect(
                  ui.Rect.fromLTWH(
                    random.nextDouble() * size.width,
                    random.nextDouble() * size.height,
                    1,
                    1,
                  ),
                  ui.Paint()
                    ..color = ui.Color(0xFF000000 | random.nextInt(1 << 24)),
                );
              }
            },
          ),
      });
      const policy = MotionPolicy(maxBytes: 6000000);
      final scene = (await export.open([
        _text(letters.join()),
      ], policy: policy))!;
      final placed = await export.write(scene);
      scene.dispose();
      expect(placed.overlays, hasLength(8));
      expect(export.files, hasLength(8));
      expect(
        export.read(placed.overlays.last.loop).loop.size.width,
        lessThan(120),
      );
      final bytes = [
        for (final file in export.directory.listSync()) file.statSync().size,
      ].reduce((a, b) => a + b);
      expect(bytes, lessThanOrEqualTo(policy.maxBytes));
    });
  });

  group('over the limit', () {
    // Noise does not pack: a frame takes all its bytes.
    FakeMovingContent noise() {
      final random = math.Random(3);
      return FakeMovingContent(
        paint: (canvas, size, index) {
          for (var i = 0; i < 4000; i++) {
            canvas.drawRect(
              ui.Rect.fromLTWH(
                random.nextDouble() * size.width,
                random.nextDouble() * size.height,
                1,
                1,
              ),
              ui.Paint()
                ..color = ui.Color(0xFF000000 | random.nextInt(1 << 24)),
            );
          }
        },
      );
    }

    test('only what is heavy is smaller, and all stay within it', () async {
      final export = _Export({'duck': FakeMovingContent(), 'film': noise()});
      const policy = MotionPolicy(maxBytes: 1000000);
      final scene = (await export.open([
        _entity('film', x: 20),
        _entity('duck', x: 60),
      ], policy: policy))!;
      final placed = await export.write(scene);
      scene.dispose();

      final [film, duck] = placed.overlays;
      expect(export.read(duck.loop).loop.size.width, 200);
      expect(export.read(film.loop).loop.size.width, inInclusiveRange(64, 180));
      expect(film.size, SourceSize(20, 20));
      expect(export.files, {film.loop.value, duck.loop.value});
      final bytes = [
        for (final file in export.directory.listSync()) file.statSync().size,
      ].reduce((a, b) => a + b);
      expect(bytes, lessThanOrEqualTo(policy.maxBytes));
      expect(export.progress, [...export.progress]..sort());
    });

    test('what does not fit at all fails, and leaves nothing', () async {
      final export = _Export({'film': noise()});
      final scene = (await export.open([
        _entity('film'),
      ], policy: const MotionPolicy(maxBytes: 2000)))!;
      await expectLater(
        export.write(scene),
        throwsA(
          isA<EditRenderFailed>().having(
            (error) => error.code,
            'code',
            EditRenderFailed.tooLarge,
          ),
        ),
      );
      scene.dispose();
      expect(export.files, isEmpty);
    });
  });

  test('cancelled, or failed by the host, it leaves no half file', () async {
    final duck = FakeMovingContent();
    final export = _Export({'duck': duck});
    final scene = (await export.open([_entity('duck')]))!;

    final token = CancellationToken();
    final writing = export.write(scene, cancellation: token);
    await _until(() => duck.asked.length > 5);
    token.cancel();
    await expectLater(
      writing,
      throwsA(
        isA<EditRenderFailed>().having(
          (error) => error.code,
          'code',
          EditRenderFailed.cancelled,
        ),
      ),
    );
    expect(export.files, isEmpty);

    final failing = export.write(scene);
    final before = duck.asked.length;
    await _until(() => duck.asked.length > before + 5);
    duck.failure = StateError('no frame');
    await expectLater(failing, throwsA(isA<EditRenderFailed>()));
    expect(export.files, isEmpty);
    scene.dispose();
  });
}

Future<void> _until(bool Function() isSo) async {
  for (var i = 0; i < 2000 && !isSo(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  expect(isSo(), isTrue, reason: 'never happened');
}
