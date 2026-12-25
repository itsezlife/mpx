import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/edit/edit_grid.dart';
import 'package:mpx_core/src/edit/recipe_keys.dart';
import 'package:mpx_core/src/edit/stroke_path.dart';

/// What of the picture stays when it is cut out: a mask over the picture, its
/// paint and its entities.
///
/// The mask starts as [baseMask], or as the whole picture without one; the
/// [strokes] then erase from it and restore to it, in order. It multiplies
/// the picture's alpha, and the outline is drawn under what is left.
@immutable
final class CutoutPart {
  /// Creates the part; [outline] clamps to 0 to 1. A stroke without points is
  /// left out.
  CutoutPart({
    this.baseMask,
    Iterable<MaskStroke> strokes = const [],
    double outline = 0,
  }) : strokes = List.unmodifiable(
         strokes.where((stroke) => !stroke.path.isEmpty),
       ),
       outline = EditGrid.fraction(outline, 'outline');

  /// The greyscale mask file the cut starts from, white where the picture
  /// stays; null for the whole picture.
  final RecipeAssetId? baseMask;

  /// The changes made by hand, first to last.
  final List<MaskStroke> strokes;

  /// The outline's width, 0 (none) to 1 (the widest the editor offers).
  final double outline;

  /// Whether nothing is cut or outlined.
  bool get isIdentity => baseMask == null && strokes.isEmpty && outline == 0;

  /// The file the part uses, if any.
  Set<RecipeAssetId> get assets => {?baseMask};

  /// This part with the given fields replaced; [withBaseMask] sets
  /// [baseMask].
  CutoutPart copyWith({Iterable<MaskStroke>? strokes, double? outline}) =>
      CutoutPart(
        baseMask: baseMask,
        strokes: strokes ?? this.strokes,
        outline: outline ?? this.outline,
      );

  /// This part starting from [baseMask], or from the whole picture when null.
  CutoutPart withBaseMask(RecipeAssetId? baseMask) =>
      CutoutPart(baseMask: baseMask, strokes: strokes, outline: outline);

  @override
  bool operator ==(Object other) =>
      identical(other, this) ||
      other is CutoutPart &&
          other.baseMask == baseMask &&
          listEquals(other.strokes, strokes) &&
          other.outline == outline;

  @override
  int get hashCode => Object.hash(baseMask, Object.hashAll(strokes), outline);

  @override
  String toString() =>
      'CutoutPart(mask: ${baseMask != null}, ${strokes.length} strokes, '
      'outline: $outline)';
}

/// What a stroke on the mask does. The [name] is its identity in a stored
/// recipe.
enum MaskMode {
  /// Takes the picture away.
  erase,

  /// Brings it back.
  restore,
}

/// One stroke on the mask.
@immutable
final class MaskStroke {
  /// Creates the stroke.
  MaskStroke({required this.mode, required double size, required this.path})
    : size = EditGrid.lengthAtLeast(EditGrid.minLength, size, 'size');

  /// What it does.
  final MaskMode mode;

  /// Its width in source pixels, before each point's own factor.
  final double size;

  /// Where it goes.
  final StrokePath path;

  @override
  bool operator ==(Object other) =>
      identical(other, this) ||
      other is MaskStroke &&
          other.mode == mode &&
          other.size == size &&
          other.path == path;

  @override
  int get hashCode => Object.hash(mode, size, path);

  @override
  String toString() => 'MaskStroke(${mode.name}, $size, $path)';
}
