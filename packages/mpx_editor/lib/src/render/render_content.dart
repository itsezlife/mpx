import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/render/edit_render_failed.dart';
import 'package:mpx_editor/src/render/edit_source.dart';
import 'package:mpx_editor/src/render/host_picture.dart';

/// What a recipe only names and a render has to get from the host: the files
/// it owns and the pictures of host content.
final class RenderContent {
  /// Creates the content from the host's answers. Without one, a recipe that
  /// needs it fails the render.
  const RenderContent({
    this.asset,
    this.entityPicture,
    this.typefaces = EntityTypefaces.system,
    this.leftOut = const {},
  });

  /// Assets as files in [directory], as a host stores them.
  RenderContent.directory(
    String directory, {
    EntityPicture? entityPicture,
    EntityTypefaces typefaces = EntityTypefaces.system,
  }) : this(
         asset: (id) => EditSource.file('$directory/${id.value}'),
         entityPicture: entityPicture,
         typefaces: typefaces,
       );

  /// Where the file of an asset is.
  final EditSource Function(RecipeAssetId id)? asset;

  /// The pictures of host content.
  final EntityPicture? entityPicture;

  /// What the texts' typefaces are: the same as the policy of whoever edits
  /// them.
  final EntityTypefaces typefaces;

  /// The pictures inside of texts whose places stay empty, because something
  /// else draws them. An entity that is such a picture as a whole is drawn.
  final Set<HostContentKey> leftOut;

  /// This content with the places of [pictures] in texts left empty.
  RenderContent leavingOut(Set<HostContentKey> pictures) => RenderContent(
    asset: asset,
    entityPicture: entityPicture,
    typefaces: typefaces,
    leftOut: pictures,
  );

  /// The picture in the file [id], within [maxSide] pixels when given; the
  /// caller disposes it. Fails with [EditRenderFailed.missingAsset].
  Future<ui.Image> loadAsset(RecipeAssetId id, {int? maxSide}) async {
    try {
      final source = asset?.call(id);
      if (source == null) {
        throw const EditRenderFailed(EditRenderFailed.missingAsset);
      }
      final loaded = await source.load(
        (size) => maxSide == null ? size : size.within(maxSide),
      );
      return loaded.image;
    } on EditRenderFailed catch (error, stackTrace) {
      Error.throwWithStackTrace(
        EditRenderFailed(EditRenderFailed.missingAsset, cause: error.cause),
        stackTrace,
      );
    }
  }

  /// The picture of host content [key]; the caller disposes it. Fails with
  /// [EditRenderFailed.missingContent].
  Future<HostPicture> loadEntity(HostContentKey key, int maxSide) async {
    final picture = await _host<HostPicture?>(
      () async => entityPicture?.call(key, maxSide),
    );
    return picture ??
        (throw const EditRenderFailed(EditRenderFailed.missingContent));
  }

  /// The picture of host content [key] standing still, a moving one at its
  /// first frame; the caller disposes it. Fails as [loadEntity] does.
  Future<ui.Image> loadEntityStill(HostContentKey key, int maxSide) async {
    switch (await loadEntity(key, maxSide)) {
      case HostPicture$Still(:final image):
        return image;
      case final HostPicture$Animated picture:
        try {
          return await frameOf(picture, Duration.zero, maxSide);
        } finally {
          picture.dispose();
        }
    }
  }

  /// [picture] at [time]; the caller disposes the image, and the picture still.
  /// Fails with [EditRenderFailed.missingContent].
  Future<ui.Image> frameOf(
    HostPicture$Animated picture,
    Duration time,
    int maxSide,
  ) => _host(() => picture.frameAt(time, maxSide));

  // What the host answers, whatever it throws being that it has nothing.
  static Future<T> _host<T>(Future<T> Function() ask) async {
    try {
      return await ask();
    } on Object catch (error, stackTrace) {
      Error.throwWithStackTrace(
        EditRenderFailed(EditRenderFailed.missingContent, cause: error),
        stackTrace,
      );
    }
  }
}

/// Sizes a picture is read or drawn at.
extension RenderDimensions on MediaDimensions {
  /// This size scaled by [scale] to whole pixels, at least one.
  MediaDimensions scaled(double scale) => MediaDimensions(
    (width * scale).round().clamp(1, 1 << 30),
    (height * scale).round().clamp(1, 1 << 30),
  );

  /// This size, or the largest of its shape whose longer side is [maxSide].
  MediaDimensions within(int maxSide) {
    final longest = width > height ? width : height;
    return longest <= maxSide ? this : scaled(maxSide / longest);
  }
}
