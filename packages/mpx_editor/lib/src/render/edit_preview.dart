import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/paint/paint.dart';
import 'package:mpx_editor/src/render/edit_frame.dart';
import 'package:mpx_editor/src/render/edit_picture.dart';
import 'package:mpx_editor/src/render/edit_source.dart';
import 'package:mpx_editor/src/render/render_content.dart';

/// The picture an editor shows while a recipe changes: the source, reduced to
/// the screen, with every edit drawn on it.
///
/// It draws with the steps the still is made with, so what is seen is what is
/// exported. Set [recipe] for each change, a slider's every move too, and
/// draw when it notifies; nothing is skipped and nothing waits.
final class EditPreview extends ChangeNotifier {
  EditPreview._(
    LoadedSource source, {
    required EditRecipe? recipe,
    required RenderContent content,
    required PaintRaster? paintRaster,
  }) : _recipe = recipe ?? EditRecipe(source: RecipeSource(source.size)) {
    _picture = EditPicture(
      source,
      content: content,
      paintRaster: paintRaster,
      onChanged: notifyListeners,
    )..show(_recipe);
  }

  /// Reads [source] at no more than [maxSide] pixels on its longer side, and
  /// shows [recipe], or the source as it is without one.
  ///
  /// [maxSide] is the longer side of the place it is shown in, in physical
  /// pixels. [paintRaster] says how finished strokes are kept; the platform's
  /// when null. Fails with an `EditRenderFailed` when the source cannot be read.
  static Future<EditPreview> load(
    EditSource source, {
    required int maxSide,
    EditRecipe? recipe,
    RenderContent content = const RenderContent(),
    PaintRaster? paintRaster,
  }) async {
    final loaded = await source.load(
      (size) => size.within(math.max(1, maxSide)),
    );
    return EditPreview._(
      LoadedSource(
        image: loaded.image,
        size: recipe?.source.size ?? loaded.size,
      ),
      recipe: recipe,
      content: content,
      paintRaster: paintRaster,
    );
  }

  late final EditPicture _picture;

  /// The upright size of the original: what a new recipe is made for.
  MediaDimensions get sourceSize => _picture.scope.sourceSize;

  /// The recipe it shows.
  EditRecipe get recipe => _recipe;
  EditRecipe _recipe;
  set recipe(EditRecipe recipe) {
    if (recipe == _recipe) return;
    _recipe = recipe;
    _picture.show(recipe);
    notifyListeners();
  }

  /// Where the picture lies in the result.
  EditFrame get frame => EditFrame(sourceSize, _recipe.geometry);

  /// Whether it shows all of [recipe], or for how much it still loads
  /// something: a shader the first time, a host's picture.
  bool get isSettled => _picture.isSettled;

  /// Why an edit of [recipe] does not show, or null. The rest is drawn; the
  /// still would fail with this.
  Object? get failure => _picture.failure;

  /// The untouched source, at the size it was read in.
  Future<PixelImage> readSource() => _picture.readSource();

  /// How much is seen of what the cutout takes away, 0 to 1: while the user
  /// brings some of it back. A still never shows it.
  double get ghost => _picture.scope.ghost;
  set ghost(double ghost) {
    if (ghost == _picture.scope.ghost) return;
    _picture.scope.ghost = ghost;
    notifyListeners();
  }

  /// Draws the result into a rectangle of [size] at the origin, cut to [clip]
  /// when the output will be. Keep the shape of [frame].
  void paint(ui.Canvas canvas, ui.Size size, {OutputClip? clip}) =>
      _picture.paintResult(canvas, size, clip: clip);

  /// Draws the whole picture before the crop, in source space: for a view
  /// that shows what the crop leaves out and places the picture itself.
  void paintSource(ui.Canvas canvas) => _picture.paintSource(canvas);

  @override
  void dispose() {
    _picture.dispose();
    super.dispose();
  }
}
