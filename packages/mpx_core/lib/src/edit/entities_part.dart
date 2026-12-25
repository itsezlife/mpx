import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/edit/edit_color.dart';
import 'package:mpx_core/src/edit/edit_grid.dart';
import 'package:mpx_core/src/edit/recipe_keys.dart';
import 'package:mpx_core/src/edit/source_space.dart';

/// What was laid over the picture and can still be moved: texts, the host's
/// own content and photos, in drawing order (the last is in front). Shapes are
/// paint, not entities.
@immutable
final class EntitiesPart {
  /// Creates the part from a copy of [entities]. A text with nothing but
  /// white space is left out. Throws an [ArgumentError] when two entities
  /// share an id.
  EntitiesPart(Iterable<EditEntity> entities)
    : entities = List.unmodifiable(_unique(entities.where(_shows)));

  /// The entities, back to front.
  final List<EditEntity> entities;

  /// Whether nothing is laid over.
  bool get isIdentity => entities.isEmpty;

  /// The host content the entities use, pictures inside texts included: what
  /// a host resolves before a render and attaches to what it sends.
  Set<HostContentKey> get hostContent => {
    for (final entity in entities)
      ...switch (entity) {
        EditEntity$Text(:final pictures) => [
          for (final picture in pictures) picture.content,
        ],
        EditEntity$Host(:final content) => [content],
        EditEntity$Photo() => const [],
      },
  };

  /// The files the entities use.
  Set<RecipeAssetId> get assets => {
    for (final entity in entities)
      if (entity case EditEntity$Photo(:final asset)) asset,
  };

  static bool _shows(EditEntity entity) => switch (entity) {
    EditEntity$Text(:final text) => text.trim().isNotEmpty,
    EditEntity$Host() || EditEntity$Photo() => true,
  };

  static Iterable<EditEntity> _unique(Iterable<EditEntity> entities) sync* {
    final ids = <EntityId>{};
    for (final entity in entities) {
      if (!ids.add(entity.id)) {
        throw ArgumentError.value(entity.id.value, 'entities', 'Repeated id');
      }
      yield entity;
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(other, this) ||
      other is EntitiesPart && listEquals(other.entities, entities);

  @override
  int get hashCode => Object.hashAll(entities);

  @override
  String toString() => 'EntitiesPart(${entities.length} entities)';
}

/// Where an entity stands: the one thing a move, a pinch, a turn and a flip
/// change, whatever the entity is.
///
/// The entity's own picture is mirrored left to right, scaled, turned, then
/// put with its middle at [center].
@immutable
final class EntityPlacement {
  /// Creates the placement; throws an [ArgumentError] unless [scale] is above
  /// 0. How far an entity may scale is the editor's policy.
  EntityPlacement({
    required this.center,
    double scale = 1,
    this.angle = EditAngle.zero,
    this.mirrored = false,
  }) : scale = scale > 0
           ? EditGrid.fraction(
               scale,
               'scale',
               min: EditGrid.minFraction,
               max: double.maxFinite,
             )
           : throw ArgumentError.value(scale, 'scale', 'Not above 0');

  /// Its middle.
  final SourcePoint center;

  /// Its size against its own size at 1.
  final double scale;

  /// Its turn.
  final EditAngle angle;

  /// Whether it is flipped left to right.
  final bool mirrored;

  /// This placement with the given fields replaced.
  EntityPlacement copyWith({
    SourcePoint? center,
    double? scale,
    EditAngle? angle,
    bool? mirrored,
  }) => EntityPlacement(
    center: center ?? this.center,
    scale: scale ?? this.scale,
    angle: angle ?? this.angle,
    mirrored: mirrored ?? this.mirrored,
  );

  @override
  bool operator ==(Object other) =>
      other is EntityPlacement &&
      other.center == center &&
      other.scale == scale &&
      other.angle == angle &&
      other.mirrored == mirrored;

  @override
  int get hashCode => Object.hash(center, scale, angle, mirrored);

  @override
  String toString() =>
      'EntityPlacement($center, x$scale, ${angle.degrees}°, '
      'mirrored: $mirrored)';
}

/// One thing laid over the picture.
@immutable
sealed class EditEntity {
  const EditEntity({required this.id, required this.placement});

  /// A text.
  factory EditEntity.text({
    required EntityId id,
    required EntityPlacement placement,
    required String text,
    required EntityTextStyle style,
    required EditColor color,
    required TypefaceKey typeface,
    required EntityTextAlign align,
    required double size,
    required double maxWidth,
    Iterable<InlinePicture> pictures,
  }) = EditEntity$Text;

  /// Content the host names by [content] and draws itself.
  const factory EditEntity.host({
    required EntityId id,
    required EntityPlacement placement,
    required HostContentKey content,
    required HostContentHint hint,
    required SourceSize baseSize,
    required bool animated,
  }) = EditEntity$Host;

  /// A photo from the file [asset].
  const factory EditEntity.photo({
    required EntityId id,
    required EntityPlacement placement,
    required RecipeAssetId asset,
    required SourceSize baseSize,
  }) = EditEntity$Photo;

  /// Its identity in the part.
  final EntityId id;

  /// Where it stands.
  final EntityPlacement placement;

  /// The same entity standing at [placement].
  EditEntity withPlacement(EntityPlacement placement);
}

/// How a text is set off from the picture. The [name] is its identity in a
/// stored recipe.
enum EntityTextStyle {
  /// On a frame of its colour, the letters black or white to be read.
  filled,

  /// On a see-through frame.
  semi,

  /// In its colour, on a black or white frame.
  framed,

  /// In its colour, without a frame.
  plain,
}

/// The side the lines of a text line up on. The [name] is its identity in a
/// stored recipe.
enum EntityTextAlign {
  /// Where the text's direction starts.
  start,

  /// In the middle.
  center,

  /// Where the text's direction ends.
  end,
}

/// A host picture inside a text, drawn in place of a range of it.
@immutable
final class InlinePicture {
  /// Creates the picture for the UTF-16 units from [start] to before [end];
  /// throws an [ArgumentError] when the range is empty or starts before 0.
  InlinePicture({
    required this.start,
    required this.end,
    required this.content,
  }) {
    if (start < 0 || end <= start) {
      throw ArgumentError('Not a range: $start to $end');
    }
  }

  /// The first UTF-16 unit it replaces.
  final int start;

  /// The unit after the last one it replaces.
  final int end;

  /// The host's name for the picture.
  final HostContentKey content;

  @override
  bool operator ==(Object other) =>
      other is InlinePicture &&
      other.start == start &&
      other.end == end &&
      other.content == content;

  @override
  int get hashCode => Object.hash(start, end, content);

  @override
  String toString() => 'InlinePicture($start to $end)';
}

/// A text; see [EditEntity.text].
final class EditEntity$Text extends EditEntity {
  /// Creates the text; [pictures] are put in order. Throws an [ArgumentError]
  /// when they overlap or reach past the text, or when [size] is not above 0.
  EditEntity$Text({
    required super.id,
    required super.placement,
    required this.text,
    required this.style,
    required this.color,
    required this.typeface,
    required this.align,
    required double size,
    required double maxWidth,
    Iterable<InlinePicture> pictures = const [],
  }) : pictures = _ordered(pictures, text),
       size = size > 0
           ? EditGrid.fraction(
               size,
               'size',
               min: EditGrid.minFraction,
               max: double.maxFinite,
             )
           : throw ArgumentError.value(size, 'size', 'Not above 0'),
       maxWidth = EditGrid.lengthAtLeast(1, maxWidth, 'maxWidth');

  /// What it says.
  final String text;

  /// The host pictures inside it, in the order of the text.
  final List<InlinePicture> pictures;

  /// How it is set off from the picture.
  final EntityTextStyle style;

  /// Its colour; which part of it takes the colour is the [style]'s.
  final EditColor color;

  /// Its typeface.
  final TypefaceKey typeface;

  /// The side its lines line up on.
  final EntityTextAlign align;

  /// Its font size as a fraction of the source's width, before the
  /// placement's scale.
  final double size;

  /// How wide it may get with its frame, in source pixels, before the
  /// placement's scale; longer lines break.
  final double maxWidth;

  @override
  EditEntity$Text withPlacement(EntityPlacement placement) =>
      copyWith(placement: placement);

  /// This text with the given fields replaced. A new [text] needs its own
  /// [pictures] when the old ones no longer fit it.
  EditEntity$Text copyWith({
    EntityPlacement? placement,
    String? text,
    Iterable<InlinePicture>? pictures,
    EntityTextStyle? style,
    EditColor? color,
    TypefaceKey? typeface,
    EntityTextAlign? align,
    double? size,
    double? maxWidth,
  }) => EditEntity$Text(
    id: id,
    placement: placement ?? this.placement,
    text: text ?? this.text,
    pictures: pictures ?? this.pictures,
    style: style ?? this.style,
    color: color ?? this.color,
    typeface: typeface ?? this.typeface,
    align: align ?? this.align,
    size: size ?? this.size,
    maxWidth: maxWidth ?? this.maxWidth,
  );

  static List<InlinePicture> _ordered(
    Iterable<InlinePicture> pictures,
    String text,
  ) {
    final ordered = [...pictures]..sort((a, b) => a.start - b.start);
    var free = 0;
    for (final InlinePicture(:start, :end) in ordered) {
      if (start < free || end > text.length) {
        throw ArgumentError('Pictures overlap or reach past the text');
      }
      free = end;
    }
    return List.unmodifiable(ordered);
  }

  @override
  bool operator ==(Object other) =>
      identical(other, this) ||
      other is EditEntity$Text &&
          other.id == id &&
          other.placement == placement &&
          other.text == text &&
          listEquals(other.pictures, pictures) &&
          other.style == style &&
          other.color == color &&
          other.typeface == typeface &&
          other.align == align &&
          other.size == size &&
          other.maxWidth == maxWidth;

  @override
  int get hashCode => Object.hash(
    id,
    placement,
    text,
    Object.hashAll(pictures),
    style,
    color,
    typeface,
    align,
    size,
    maxWidth,
  );

  // Without the text itself: it is the user's, and this reaches logs.
  @override
  String toString() =>
      'EditEntity.text(${id.value}, ${text.length} units, ${style.name})';
}

/// What the host content is, for tools that treat kinds apart. The [name] is
/// its identity in a stored recipe.
enum HostContentHint {
  /// A sticker.
  sticker,

  /// An emoji.
  emoji,

  /// Any other image.
  image,
}

/// Host content; see [EditEntity.host].
final class EditEntity$Host extends EditEntity {
  /// Creates the entity.
  const EditEntity$Host({
    required super.id,
    required super.placement,
    required this.content,
    required this.hint,
    required this.baseSize,
    required this.animated,
  });

  /// The host's name for it.
  final HostContentKey content;

  /// What it is.
  final HostContentHint hint;

  /// Its size at scale 1.
  final SourceSize baseSize;

  /// Whether the host can play it.
  final bool animated;

  @override
  EditEntity$Host withPlacement(EntityPlacement placement) => EditEntity$Host(
    id: id,
    placement: placement,
    content: content,
    hint: hint,
    baseSize: baseSize,
    animated: animated,
  );

  @override
  bool operator ==(Object other) =>
      other is EditEntity$Host &&
      other.id == id &&
      other.placement == placement &&
      other.content == content &&
      other.hint == hint &&
      other.baseSize == baseSize &&
      other.animated == animated;

  @override
  int get hashCode =>
      Object.hash(id, placement, content, hint, baseSize, animated);

  @override
  String toString() => 'EditEntity.host(${id.value}, ${hint.name})';
}

/// A photo; see [EditEntity.photo].
final class EditEntity$Photo extends EditEntity {
  /// Creates the entity.
  const EditEntity$Photo({
    required super.id,
    required super.placement,
    required this.asset,
    required this.baseSize,
  });

  /// Its file.
  final RecipeAssetId asset;

  /// Its size at scale 1, so it can be laid out before the file is read.
  final SourceSize baseSize;

  @override
  EditEntity$Photo withPlacement(EntityPlacement placement) => EditEntity$Photo(
    id: id,
    placement: placement,
    asset: asset,
    baseSize: baseSize,
  );

  @override
  bool operator ==(Object other) =>
      other is EditEntity$Photo &&
      other.id == id &&
      other.placement == placement &&
      other.asset == asset &&
      other.baseSize == baseSize;

  @override
  int get hashCode => Object.hash(id, placement, asset, baseSize);

  @override
  String toString() => 'EditEntity.photo(${id.value})';
}
