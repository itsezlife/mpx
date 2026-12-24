import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entity_text_painter.dart';
import 'package:mpx_editor/src/render/edit_render_failed.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';

/// Lays texts, host content and photos over the paint.
///
/// A picture is asked for once and kept as long as the step, one that is
/// deleted too: an undo shows it again at once. A missing one fails the
/// render. Host content that moves is the still picture the host gives for
/// it.
final class EntitiesStep extends RenderStep<EntitiesPart> {
  /// The longest side a picture is asked for. It does not follow the entity's
  /// scale: a pinch would wait for the host.
  static const int _maxPictureSide = 1920;

  final Map<Object, ui.Image> _pictures = {};
  EntityTextPainters? _texts;

  @override
  EntitiesPart? partOf(EditRecipe recipe) => recipe.entities;

  @override
  Future<void>? prepare(
    EntitiesPart part,
    RenderScope scope,
    RenderBelow below,
  ) {
    for (final entity in part.entities) {
      if (entity case EditEntity$Text(
        :final pictures,
      ) when pictures.isNotEmpty) {
        throw const EditRenderFailed(
          EditRenderFailed.unsupportedEdit,
          detail: 'a picture inside a text',
        );
      }
    }
    final missing = <Object, Future<ui.Image> Function()>{};
    final maxSide = math.min(
      _maxPictureSide,
      math.max(scope.pixels.width, scope.pixels.height),
    );
    for (final entity in part.entities) {
      final key = _pictureOf(entity);
      if (key == null || _pictures.containsKey(key)) continue;
      missing[key] = switch (entity) {
        EditEntity$Host(:final content) => () => scope.content.loadEntity(
          content,
          maxSide,
        ),
        EditEntity$Photo(:final asset) => () => scope.content.loadAsset(
          asset,
          maxSide: maxSide,
        ),
        EditEntity$Text() => throw StateError('A text has no picture'),
      };
    }
    return missing.isEmpty ? null : _load(missing);
  }

  // Waits for all, also when one fails: what came is kept, not leaked.
  Future<void> _load(Map<Object, Future<ui.Image> Function()> missing) =>
      Future.wait([
        for (final MapEntry(:key, value: load) in missing.entries)
          Future.sync(load).then((image) => _pictures[key] = image),
      ]);

  @override
  void paint(
    ui.Canvas canvas,
    EntitiesPart part,
    RenderScope scope,
    RenderBelow below,
  ) {
    below.paint(canvas);
    final texts = _texts ??= EntityTextPainters(scope.sourceSize);
    for (final entity in part.entities) {
      final EntityPlacement(:center, :angle, :scale, :mirrored) =
          entity.placement;
      canvas
        ..save()
        ..translate(center.x, center.y)
        ..rotate(angle.radians)
        ..scale(mirrored ? -scale : scale, scale);
      switch (entity) {
        case final EditEntity$Text text:
          texts.of(text).paint(canvas);
        case EditEntity$Host(:final baseSize):
        case EditEntity$Photo(:final baseSize):
          _paintPicture(canvas, _pictures[_pictureOf(entity)]!, baseSize);
      }
      canvas.restore();
    }
  }

  // Fitted into [box] about the origin, in its own shape: the host's picture
  // may differ from what it said by a rounding, or more.
  static void _paintPicture(ui.Canvas canvas, ui.Image image, SourceSize box) {
    final factor = math.min(box.width / image.width, box.height / image.height);
    canvas.drawImageRect(
      image,
      ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      ui.Rect.fromCenter(
        center: ui.Offset.zero,
        width: image.width * factor,
        height: image.height * factor,
      ),
      ui.Paint()
        ..filterQuality = ui.FilterQuality.medium
        ..isAntiAlias = true,
    );
  }

  // What names the picture of [entity]. A host's key and a file may read the
  // same, so each says which it is.
  static Object? _pictureOf(EditEntity entity) => switch (entity) {
    EditEntity$Text() => null,
    EditEntity$Host(:final content) => (host: content.value),
    EditEntity$Photo(:final asset) => (photo: asset.value),
  };

  @override
  void dispose() {
    for (final image in _pictures.values) {
      image.dispose();
    }
    _pictures.clear();
    _texts?.dispose();
    super.dispose();
  }
}
