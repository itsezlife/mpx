import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entity_text_painter.dart';
import 'package:mpx_editor/src/render/host_picture.dart';
import 'package:mpx_editor/src/render/preview_motion.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';

/// Lays texts, host content and photos over the paint. A text is laid out in
/// source pixels whatever the picture's size, so its lines break the same.
///
/// A picture is asked for once and kept as long as the step, one that is
/// deleted too: an undo shows it again at once. A missing one fails the
/// render. Host content that moves plays in a preview; elsewhere, and in an
/// entity that does not say it moves, it is its first frame.
final class EntitiesStep extends RenderStep<EntitiesPart> {
  /// The longest side a picture is asked for. It does not follow the entity's
  /// scale: a pinch would wait for the host.
  static const int _maxPictureSide = 1920;

  final Map<Object, _Picture> _pictures = {};
  EntityTextPainters? _texts;

  @override
  EntitiesPart? partOf(EditRecipe recipe) => recipe.entities;

  @override
  Future<void>? prepare(
    EntitiesPart part,
    RenderScope scope,
    RenderBelow below,
  ) {
    final missing = <Object, Future<_Picture> Function()>{};
    final maxSide = math.min(
      _maxPictureSide,
      math.max(scope.pixels.width, scope.pixels.height),
    );
    for (final content in part.hostContent) {
      if (_pictures.containsKey(_hostKey(content))) continue;
      missing[_hostKey(content)] = () => _loadHost(content, scope, maxSide);
    }
    for (final asset in part.assets) {
      if (_pictures.containsKey(_photoKey(asset))) continue;
      missing[_photoKey(asset)] = () =>
          scope.content.loadAsset(asset, maxSide: maxSide).then(_Picture.new);
    }
    return missing.isEmpty ? null : _load(missing);
  }

  static Future<_Picture> _loadHost(
    HostContentKey key,
    RenderScope scope,
    int maxSide,
  ) async {
    final content = scope.content;
    final motion = scope.motion;
    if (motion == null) {
      return _Picture(await content.loadEntityStill(key, maxSide));
    }
    switch (await content.loadEntity(key, maxSide)) {
      case HostPicture$Still(:final image):
        return _Picture(image);
      case final HostPicture$Animated picture:
        try {
          final first = await content.frameOf(
            picture,
            Duration.zero,
            math.min(maxSide, PreviewMotion.maxSide),
          );
          return _Picture(first, moving: motion.play(picture, first));
        } on Object {
          picture.dispose();
          rethrow;
        }
    }
  }

  // Waits for all, also when one fails: what came is kept, not leaked.
  Future<void> _load(Map<Object, Future<_Picture> Function()> missing) =>
      Future.wait([
        for (final MapEntry(:key, value: load) in missing.entries)
          Future.sync(load).then((picture) => _pictures[key] = picture),
      ]);

  @override
  Object? momentOf(EntitiesPart part, RenderScope scope) =>
      part.entities.any(
        (entity) =>
            entity is EditEntity$Host &&
            entity.animated &&
            (_pictures[_hostKey(entity.content)]?.moving?.moves ?? false),
      )
      ? scope.motion?.revision
      : null;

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
                paintPicture: (content, place) => _paintPicture(
                  canvas,
                  _pictures[_hostKey(content)]!.image,
                  place,
                ),
              );
        case EditEntity$Host(:final content, :final baseSize, :final animated):
          final picture = _pictures[_hostKey(content)]!;
          final box = _around(baseSize);
          _paintPicture(canvas, switch (picture.moving) {
            final moving? when animated => scope.motion!.imageOf(
              moving,
              canvas,
              box,
            ),
            _ => picture.image,
          }, box);
        case EditEntity$Photo(:final asset, :final baseSize):
          _paintPicture(
            canvas,
            _pictures[_photoKey(asset)]!.image,
            _around(baseSize),
          );
      }
      canvas.restore();
    }
  }

  static ui.Rect _around(SourceSize size) => ui.Rect.fromCenter(
    center: ui.Offset.zero,
    width: size.width,
    height: size.height,
  );

  // Fitted into the middle of [box], in its own shape: the host's picture
  // may differ from what it said by a rounding, or more.
  static void _paintPicture(ui.Canvas canvas, ui.Image image, ui.Rect box) {
    final factor = math.min(box.width / image.width, box.height / image.height);
    canvas.drawImageRect(
      image,
      ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      ui.Rect.fromCenter(
        center: box.center,
        width: image.width * factor,
        height: image.height * factor,
      ),
      ui.Paint()
        ..filterQuality = ui.FilterQuality.medium
        ..isAntiAlias = true,
    );
  }

  // A host's key and a file may read the same, so each says which it is.
  static Object _hostKey(HostContentKey content) => (host: content.value);
  static Object _photoKey(RecipeAssetId asset) => (photo: asset.value);

  @override
  void dispose() {
    for (final picture in _pictures.values) {
      picture.dispose();
    }
    _pictures.clear();
    _texts?.dispose();
    super.dispose();
  }
}

/// What an entity shows: an image, or what plays, whose first frame it is.
final class _Picture {
  const _Picture(this.image, {this.moving});

  final ui.Image image;
  final MovingPicture? moving;

  void dispose() {
    if (moving case final moving?) return moving.dispose();
    image.dispose();
  }
}
