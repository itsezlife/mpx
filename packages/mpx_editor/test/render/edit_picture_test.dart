import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/src/render/edit_picture.dart';
import 'package:mpx_editor/src/render/edit_render_failed.dart';
import 'package:mpx_editor/src/render/edit_source.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';
import 'package:mpx_editor/src/render/steps/render_steps.dart';

import 'render_fixtures.dart';

/// A step over the value of [tool]. It writes down what it is asked, waits
/// for [gates] when there are any, and samples the picture below when
/// [samples].
final class _Probe extends RenderStep<double> {
  _Probe(this.tool, this.log, {this.samples = false});

  final AdjustTool tool;
  final List<String> log;
  final bool samples;
  List<Completer<void>>? gates;
  ui.Image? sampled;
  double? painted;
  bool disposed = false;

  @override
  double? partOf(EditRecipe recipe) => recipe.adjust?.values[tool];

  @override
  Future<void>? prepare(double part, RenderScope scope, RenderBelow below) {
    log.add('prepare ${tool.name} $part');
    final gates = this.gates;
    if (gates == null) return null;
    final gate = Completer<void>();
    gates.add(gate);
    return gate.future;
  }

  @override
  void paint(
    ui.Canvas canvas,
    double part,
    RenderScope scope,
    RenderBelow below,
  ) {
    painted = part;
    if (samples) sampled = below.image;
    below.paint(canvas);
    log.add('paint ${tool.name} $part');
  }

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }
}

final class _Refusing extends RenderStep<AdjustPart> {
  @override
  AdjustPart? partOf(EditRecipe recipe) => recipe.adjust;

  @override
  Future<void>? prepare(
    AdjustPart part,
    RenderScope scope,
    RenderBelow below,
  ) => throw const EditRenderFailed(EditRenderFailed.notDrawn);

  @override
  void paint(
    ui.Canvas canvas,
    AdjustPart part,
    RenderScope scope,
    RenderBelow below,
  ) => fail('a step that was not prepared is left out');
}

void main() {
  late List<String> log;
  late _Probe low;
  late _Probe middle;
  late _Probe high;
  late EditPicture picture;
  late int changes;

  EditRecipe recipe(Map<AdjustTool, double> values) =>
      RenderFixtures.recipe(adjust: AdjustPart(values: values));

  void draw() =>
      RenderFixtures.draw(RenderFixtures.size, picture.paintSource).dispose();

  setUp(() {
    log = [];
    changes = 0;
    low = _Probe(AdjustTool.skin, log);
    middle = _Probe(AdjustTool.contrast, log);
    high = _Probe(AdjustTool.fade, log, samples: true);
    picture = EditPicture(
      LoadedSource(
        image: RenderFixtures.quarters(scale: 0.5),
        size: RenderFixtures.size,
      ),
      steps: [low, middle, high],
      onChanged: () => changes++,
    );
    addTearDown(picture.dispose);
  });

  test('the steps are the parts of a recipe in its order', () {
    final steps = RenderSteps.create();
    addTearDown(() {
      for (final step in steps) {
        step.dispose();
      }
    });

    expect(
      [for (final step in steps) '${step.runtimeType}'],
      [
        'SkinStep',
        'EnhanceStep',
        'SharpenStep',
        'ToneStep',
        'RegionalBlurStep',
        'PaintStep',
        'EntitiesStep',
        'CutoutStep',
      ],
    );
  });

  test('steps draw bottom up, each over the ones below; one without a part is '
      'left out', () {
    picture.show(recipe({AdjustTool.contrast: 0.5, AdjustTool.skin: 0.25}));
    expect(log, ['prepare skin 0.25', 'prepare contrast 0.5']);
    log.clear();

    draw();

    expect(log, ['paint skin 0.25', 'paint contrast 0.5']);
  });

  test('a sampled picture has the source\'s pixels and is kept while nothing '
      'below changes', () {
    picture.show(recipe({AdjustTool.fade: 0.5}));
    draw();
    expect(
      (high.sampled!.width, high.sampled!.height),
      (40, 30),
      reason: 'the source itself',
    );

    picture.show(recipe({AdjustTool.skin: 0.25, AdjustTool.fade: 0.5}));
    draw();
    final below = high.sampled!;
    expect((below.width, below.height), (40, 30));

    log.clear();
    picture.show(recipe({AdjustTool.skin: 0.25, AdjustTool.fade: 0.75}));
    draw();
    expect(high.sampled, same(below));
    expect(log, [
      'prepare skin 0.25',
      'prepare fade 0.75',
      'paint skin 0.25',
      'paint fade 0.75',
    ]);

    picture.show(recipe({AdjustTool.skin: 0.5, AdjustTool.fade: 0.75}));
    draw();
    expect(high.sampled, isNot(same(below)));
    expect(below.debugDisposed, isTrue);
  });

  test('a step that waits shows its last state, then the last value asked for, '
      'and the ones above look again', () async {
    picture.show(recipe({AdjustTool.contrast: 0.1, AdjustTool.fade: 0.5}));
    final gates = middle.gates = [];
    picture.show(recipe({AdjustTool.contrast: 0.2, AdjustTool.fade: 0.5}));
    expect(picture.isSettled, isFalse);
    draw();
    expect(middle.painted, 0.1);

    // A burst while it waits asks once more, for the last.
    picture
      ..show(recipe({AdjustTool.contrast: 0.3, AdjustTool.fade: 0.5}))
      ..show(recipe({AdjustTool.contrast: 0.4, AdjustTool.fade: 0.5}));
    expect(gates, hasLength(1));

    log.clear();
    gates.last.complete();
    await pumpEventQueue();
    expect(log, ['prepare contrast 0.4', 'prepare fade 0.5']);
    expect(changes, 1);
    draw();
    expect(middle.painted, 0.2);

    gates.last.complete();
    await picture.settled();
    expect(gates, hasLength(2));
    expect(changes, 2);
    draw();
    expect(middle.painted, 0.4);
  });

  test(
    'a new state of a step with the same part redraws what samples it',
    () async {
      final gates = middle.gates = [];
      picture.show(recipe({AdjustTool.contrast: 0.2, AdjustTool.fade: 0.5}));
      gates.last.complete();
      await picture.settled();
      draw();
      final before = high.sampled;

      picture.show(
        recipe({
          AdjustTool.skin: 0.5,
          AdjustTool.contrast: 0.2,
          AdjustTool.fade: 0.5,
        }),
      );
      draw();
      final between = high.sampled;
      expect(between, isNot(same(before)));
      gates.last.complete();
      await picture.settled();
      draw();
      expect(high.sampled, isNot(same(between)));
    },
  );

  test('a step that fails is reported, left at its last state and not asked '
      'again for the same part', () async {
    picture.show(recipe({AdjustTool.contrast: 0.1}));
    final gates = middle.gates = [];
    picture.show(recipe({AdjustTool.contrast: 0.2}));
    gates.last.completeError(StateError('no picture'));
    await expectLater(picture.settled(), throwsStateError);
    expect(picture.failure, isStateError);
    draw();
    expect(middle.painted, 0.1);

    picture.show(recipe({AdjustTool.contrast: 0.2, AdjustTool.skin: 0.5}));
    expect(gates, hasLength(1));

    picture.show(recipe({AdjustTool.contrast: 0.3}));
    expect(gates, hasLength(2));
    gates.last.complete();
    await picture.settled();
    expect(picture.failure, isNull);
  });

  test('taking the edit away clears its failure', () {
    final failing = EditPicture(
      LoadedSource(image: RenderFixtures.quarters(), size: RenderFixtures.size),
      steps: [_Refusing()],
    );
    addTearDown(failing.dispose);

    failing.show(recipe({AdjustTool.contrast: 0.5}));
    expect(failing.failure, isNotNull);
    failing.show(RenderFixtures.recipe());
    expect(failing.failure, isNull);
  });

  test('disposing lets a step that waits finish first', () async {
    final gates = middle.gates = [];
    picture.show(recipe({AdjustTool.contrast: 0.2, AdjustTool.fade: 0.5}));

    picture.dispose();
    expect(low.disposed, isTrue);
    expect(middle.disposed, isFalse);

    gates.last.complete();
    await pumpEventQueue();
    expect(middle.disposed, isTrue);
    expect(changes, 0);
  });

  test('a picture reduced without its smaller copies looks as a texture '
      'does', () async {
    const size = MediaDimensions(80, 60);
    ui.Image stripes() => RenderFixtures.draw(size, (canvas) {
      for (var x = 0; x < 80; x += 2) {
        canvas.drawRect(
          ui.Rect.fromLTWH(x.toDouble(), 0, 1, 60),
          ui.Paint()..color = const ui.Color(0xFFFFFFFF),
        );
      }
    });
    // A third of the size, where a sample falls on one stripe or another.
    const to = ui.Rect.fromLTWH(0, 0, 27, 20);
    Future<PixelImage> drawn(void Function(ui.Canvas canvas) draw) =>
        PixelImage.read(
          RenderFixtures.draw(const MediaDimensions(27, 20), draw),
        );
    Future<PixelImage> sampled(ui.FilterQuality sampling) {
      final picture = EditPicture(
        LoadedSource(image: stripes(), size: size),
        sampling: sampling,
      )..show(EditRecipe(source: const RecipeSource(size)));
      addTearDown(picture.dispose);
      return drawn((canvas) => picture.paintResult(canvas, to.size));
    }

    final texture = await drawn(
      (canvas) => canvas.drawImageRect(
        stripes(),
        const ui.Rect.fromLTWH(0, 0, 80, 60),
        to,
        ui.Paint()..filterQuality = ui.FilterQuality.low,
      ),
    );
    double off(PixelImage image) => VideoToneParity.difference(image, texture);
    expect(off(await sampled(ui.FilterQuality.low)), lessThan(1));
    expect(off(await sampled(ui.FilterQuality.medium)), greaterThan(10));
  });
}
