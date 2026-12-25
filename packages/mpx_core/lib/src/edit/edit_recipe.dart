import 'package:meta/meta.dart';
import 'package:mpx_core/src/edit/adjust_part.dart';
import 'package:mpx_core/src/edit/cutout_part.dart';
import 'package:mpx_core/src/edit/entities_part.dart';
import 'package:mpx_core/src/edit/geometry_part.dart';
import 'package:mpx_core/src/edit/paint_part.dart';
import 'package:mpx_core/src/edit/recipe_keys.dart';
import 'package:mpx_core/src/edit/source_space.dart';
import 'package:mpx_core/src/edit/video_part.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';

/// The picture or video a recipe was made for, as far as the recipe needs it.
@immutable
final class RecipeSource {
  /// Creates the source.
  const RecipeSource(this.size, {this.duration});

  /// The upright size in pixels: what source space measures.
  final MediaDimensions size;

  /// The length of a video; null for a still, or when it is not known.
  final Duration? duration;

  @override
  bool operator ==(Object other) =>
      other is RecipeSource && other.size == size && other.duration == duration;

  @override
  int get hashCode => Object.hash(size, duration);

  @override
  String toString() =>
      'RecipeSource(${size.width} x ${size.height}, $duration)';
}

/// Every change to one item over its untouched original.
///
/// A recipe is a value: nothing is baked, so an edit can be opened and
/// changed again, and the same recipe gives the same result at any size. It
/// has six parts, a closed set; an absent part changes nothing, and a recipe
/// without parts is the item as it was.
///
/// ## Order of application
///
/// The parts apply in this order, whatever order they were made in:
///
/// 1. [adjust] colours the picture;
/// 2. [paint] lies over it;
/// 3. [entities] lie over the paint;
/// 4. [cutout]: the mask multiplies the alpha of all of that, then the
///    outline goes under what is left;
/// 5. [geometry] cuts, mirrors and turns the result; an output spec's clip
///    comes after it.
///
/// [video] changes time and sound, not pixels, and has no place in the order.
/// All but the geometry work in source space (see [SourcePoint]), before the
/// crop, so changing the crop moves nothing that was painted or placed.
///
/// ## Canonical form
///
/// Values are rounded and clamped where they are made, and the recipe drops
/// parts that change nothing on its [source], fits the geometry inside the
/// picture and the times inside the video. Two recipes with the same result
/// by the same means are therefore equal, "has changes" is plain inequality
/// with the recipe an editor opened with, and equal recipes encode to equal
/// bytes, fit to key a cache.
///
/// ## Using one part
///
/// Each part is a value of its own. An engine takes and returns its part and
/// never sees the recipe; a host with one tool wraps that tool's part:
///
/// ```dart
/// final recipe = EditRecipe(
///   source: RecipeSource(size),
///   geometry: geometry,
/// );
/// ```
///
/// What the user chose about the file (`ExportSettings`) and what the host
/// wants of it (`OutputSpec`) travel beside the recipe: they do not make an
/// item edited.
@immutable
final class EditRecipe {
  /// Creates the recipe in its canonical form.
  factory EditRecipe({
    required RecipeSource source,
    GeometryPart? geometry,
    AdjustPart? adjust,
    PaintPart? paint,
    EntitiesPart? entities,
    CutoutPart? cutout,
    VideoPart? video,
  }) {
    final placed = geometry?.fittedTo(source.size);
    final timed = switch (source.duration) {
      final duration? => video?.clampedTo(duration),
      null => video,
    };
    return EditRecipe._(
      source: source,
      geometry: placed == null || placed.isIdentityOn(source.size)
          ? null
          : placed,
      adjust: adjust == null || adjust.isIdentity ? null : adjust,
      paint: paint == null || paint.isIdentity ? null : paint,
      entities: entities == null || entities.isIdentity ? null : entities,
      cutout: cutout == null || cutout.isIdentity ? null : cutout,
      video: timed == null || timed.isIdentity ? null : timed,
    );
  }

  const EditRecipe._({
    required this.source,
    required this.geometry,
    required this.adjust,
    required this.paint,
    required this.entities,
    required this.cutout,
    required this.video,
  });

  /// What it was made for.
  final RecipeSource source;

  /// What is kept of the picture and how it is turned.
  final GeometryPart? geometry;

  /// The colour changes.
  final AdjustPart? adjust;

  /// The strokes and shapes.
  final PaintPart? paint;

  /// The texts, host content and photos laid over.
  final EntitiesPart? entities;

  /// The mask and the outline.
  final CutoutPart? cutout;

  /// The trim, the sound and the cover.
  final VideoPart? video;

  /// Whether the item is as it was.
  bool get isEmpty =>
      geometry == null &&
      adjust == null &&
      paint == null &&
      entities == null &&
      cutout == null &&
      video == null;

  /// The host content it uses, for the host to resolve before a render and to
  /// attach to what it sends.
  Set<HostContentKey> get hostContent => entities?.hostContent ?? const {};

  /// The files it names. They live and die with it.
  Set<RecipeAssetId> get assets => {
    ...?entities?.assets,
    ...?cutout?.assets,
    ...?video?.assets,
  };

  /// This recipe with [geometry], or without one when null.
  EditRecipe withGeometry(GeometryPart? geometry) => EditRecipe(
    source: source,
    geometry: geometry,
    adjust: adjust,
    paint: paint,
    entities: entities,
    cutout: cutout,
    video: video,
  );

  /// This recipe with [adjust], or without one when null.
  EditRecipe withAdjust(AdjustPart? adjust) => EditRecipe(
    source: source,
    geometry: geometry,
    adjust: adjust,
    paint: paint,
    entities: entities,
    cutout: cutout,
    video: video,
  );

  /// This recipe with [paint], or without one when null.
  EditRecipe withPaint(PaintPart? paint) => EditRecipe(
    source: source,
    geometry: geometry,
    adjust: adjust,
    paint: paint,
    entities: entities,
    cutout: cutout,
    video: video,
  );

  /// This recipe with [entities], or without any when null.
  EditRecipe withEntities(EntitiesPart? entities) => EditRecipe(
    source: source,
    geometry: geometry,
    adjust: adjust,
    paint: paint,
    entities: entities,
    cutout: cutout,
    video: video,
  );

  /// This recipe with [cutout], or without one when null.
  EditRecipe withCutout(CutoutPart? cutout) => EditRecipe(
    source: source,
    geometry: geometry,
    adjust: adjust,
    paint: paint,
    entities: entities,
    cutout: cutout,
    video: video,
  );

  /// This recipe with [video], or without one when null.
  EditRecipe withVideo(VideoPart? video) => EditRecipe(
    source: source,
    geometry: geometry,
    adjust: adjust,
    paint: paint,
    entities: entities,
    cutout: cutout,
    video: video,
  );

  @override
  bool operator ==(Object other) =>
      identical(other, this) ||
      other is EditRecipe &&
          other.source == source &&
          other.geometry == geometry &&
          other.adjust == adjust &&
          other.paint == paint &&
          other.entities == entities &&
          other.cutout == cutout &&
          other.video == video;

  @override
  int get hashCode =>
      Object.hash(source, geometry, adjust, paint, entities, cutout, video);

  @override
  String toString() {
    final parts = [
      if (geometry != null) 'geometry',
      if (adjust != null) 'adjust',
      if (paint != null) 'paint',
      if (entities != null) 'entities',
      if (cutout != null) 'cutout',
      if (video != null) 'video',
    ];
    return 'EditRecipe($source, [${parts.join(', ')}])';
  }
}
