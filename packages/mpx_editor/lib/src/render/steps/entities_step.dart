import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entity_text_painter.dart';
import 'package:mpx_editor/src/render/host_pictures.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';

/// Lays texts, host content and photos over the paint. A text is laid out in
/// source pixels whatever the picture's size, so its lines break the same.
///
/// A picture is asked for once and kept as long as the step, one that is
/// deleted too: an undo shows it again at once. A missing one fails the
/// render. Host content that moves plays in a preview, inside a text too;
/// elsewhere, and in an entity that does not say it moves, it is its first
/// frame.
final class EntitiesStep extends RenderStep<EntitiesPart> {
  final Map<RecipeAssetId, ui.Image> _photos = {};
  EntityTextPainters? _texts;

  @override
  EntitiesPart? partOf(EditRecipe recipe) => recipe.entities;

  @override
  Future<void>? prepare(
    EntitiesPart part,
    RenderScope scope,
    RenderBelow below,
  ) {
    final hosts = scope.hostPictures.load(_seenIn(part, scope));
    final photos = [
      for (final asset in part.assets)
        if (!_photos.containsKey(asset))
          scope.content
              .loadAsset(asset, maxSide: scope.laidSide)
              .then((image) => _photos[asset] = image),
    ];
    if (hosts == null && photos.isEmpty) return null;
    // It waits for all, also when one fails: what came is kept, not leaked.
    return Future.wait([?hosts, ...photos]);
  }

  static Iterable<HostContentKey> _seenIn(
    EntitiesPart part,
    RenderScope scope,
  ) => [
    for (final entity in part.entities)
      ...switch (entity) {
        EditEntity$Text(:final pictures) => [
          for (final InlinePicture(:content) in pictures)
            if (!scope.content.leftOut.contains(content)) content,
        ],
        EditEntity$Host(:final content) => [content],
        EditEntity$Photo() => const <HostContentKey>[],
      },
  ];

  @override
  Object? momentOf(EntitiesPart part, RenderScope scope) =>
      part.entities.any((entity) => _plays(entity, scope))
      ? scope.motion?.revision
      : null;

  static bool _plays(EditEntity entity, RenderScope scope) => switch (entity) {
    EditEntity$Host(:final content, :final animated) =>
      animated && _moves(content, scope),
    EditEntity$Text(:final pictures) => pictures.any(
      (picture) => _moves(picture.content, scope),
    ),
    EditEntity$Photo() => false,
  };

  static bool _moves(HostContentKey content, RenderScope scope) =>
      scope.hostPictures[content]?.moving?.moves ?? false;

  @override
  void paint(
    ui.Canvas canvas,
    EntitiesPart part,
    RenderScope scope,
    RenderBelow below,
  ) {
    below.paint(canvas);
    final texts = _texts ??= EntityTextPainters(
      scope.sourceSize,
      typefaces: scope.content.typefaces,
    );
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
          texts
              .of(text)
              .paint(
                canvas,
                paintPicture: (content, place) {
                  if (scope.content.leftOut.contains(content)) return;
                  _paintHost(canvas, scope, content, place);
                },
              );
        case EditEntity$Host(:final content, :final baseSize, :final animated):
          _paintHost(
            canvas,
            scope,
            content,
            _around(baseSize),
            plays: animated,
          );
        case EditEntity$Photo(:final asset, :final baseSize):
          HostPictures.paint(canvas, _photos[asset]!, _around(baseSize));
      }
      canvas.restore();
    }
  }

  static ui.Rect _around(SourceSize size) => ui.Rect.fromCenter(
    center: ui.Offset.zero,
    width: size.width,
    height: size.height,
  );

  static void _paintHost(
    ui.Canvas canvas,
    RenderScope scope,
    HostContentKey content,
    ui.Rect box, {
    bool plays = true,
  }) {
    final picture = scope.hostPictures[content]!;
    HostPictures.paint(canvas, switch (picture.moving) {
      final moving? when plays => scope.motion!.imageOf(moving, canvas, box),
      _ => picture.image,
    }, box);
  }

  @override
  void dispose() {
    for (final photo in _photos.values) {
      photo.dispose();
    }
    _photos.clear();
    _texts?.dispose();
    super.dispose();
  }
}
