import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/paint/paint.dart';
import 'package:mpx_editor/src/paint/paint_item_drawing.dart';
import 'package:mpx_editor/src/render/render_content.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';

/// Draws a list of painted items that changes a little at a time.
///
/// ```text
/// items:  0 ........ 32 ........ 48 ........ 57  58  59
///         |checkpoint |checkpoint |top image  |  loose, each frame
/// ```
///
/// Everything below what changes lies folded in the **top image**. The item
/// that changes (the stroke in progress is the last one) and the few that are
/// not folded yet are **loose**: drawn one by one in every frame. Images of
/// earlier states, the **checkpoints**, are what an undo starts from.
///
/// Folding copies a whole image, a long frame on a phone. So it waits until
/// nothing has changed for a moment, and runs in a frame only when the loose
/// items got too many. The last item is never folded: it is the one that
/// changes or is undone next.
///
/// The first time items are drawn they are all loose. A still, which draws
/// once, thereby gets every stroke at its own size and folds nothing.
final class PaintLayers {
  /// Creates the layers over a picture of [scope].
  PaintLayers(this.scope);

  /// The sizes it is drawn at.
  final RenderScope scope;

  /// How many items have been drawn into images since the start: the work that
  /// a stroke in progress must not cause.
  @visibleForTesting
  int get foldedItems => _foldedItems;
  int _foldedItems = 0;

  PaintRaster get _raster => scope.paintRaster;

  List<PaintItem> _items = const [];
  // How many of the items lie below the one that changed last.
  int _settled = 0;
  // Images of the first so many items, fewest first. The last is the top.
  final List<_Fold> _folds = [];
  // The items above one that changes in the middle, with nothing under them.
  _Fold? _above;
  Map<PaintItem, PaintItemDrawing> _drawings = Map.identity();
  Timer? _rest;

  PaintGround? _ground;

  // The blurred copy of what the paint lies over, and what it was made of.
  ui.Image? _blurred;
  Object? _blurredKey;

  /// Draws [items], in source space, over what [canvas] shows.
  ///
  /// [blurred] is a blurred copy of the picture under them, and [below] the
  /// key of that picture; needed when one of [items] shows it.
  ///
  /// With a [ground] the items lie on that, which an eraser takes away too;
  /// [canvas] must then be a layer with nothing on it.
  void paint(
    ui.Canvas canvas,
    List<PaintItem> items, {
    ui.Image? blurred,
    Object? below,
    PaintGround? ground,
  }) {
    if (ground?.key != _ground?.key) _dropFolds(from: 0);
    _ground = ground;
    _takeBlurred(blurred, below);
    final known = _take(items);
    if (known - _folded > _raster.looseItems) _fold(known);

    final above = _above;
    final loose = items.sublist(_folded, items.length - (above?.count ?? 0));
    canvas
      ..save()
      ..clipRect(scope.fill);
    // An eraser clears its whole layer: it must not be the picture's.
    final isLayered = ground == null && loose.any(PaintItemDrawing.erases);
    if (isLayered) canvas.saveLayer(scope.fill, ui.Paint());
    if (_folds.lastOrNull case final top?) {
      scope.paintImage(canvas, top.image);
    } else {
      ground?.paint(canvas);
    }
    final drawings = Map<PaintItem, PaintItemDrawing>.identity();
    for (final item in loose) {
      (drawings[item] = _drawingOf(
        item,
      )).paint(canvas, paintBlurred: _paintBlurred);
    }
    if (above != null) scope.paintImage(canvas, above.image);
    if (isLayered) canvas.restore();
    canvas.restore();
    // Only what is drawn in the next frame too is worth its memory.
    _drawings = drawings;
  }

  /// Folds what may be folded: what happens after a rest.
  @visibleForTesting
  void settle() {
    _rest?.cancel();
    _rest = null;
    _fold(_settled);
  }

  /// Lets every image go.
  void dispose() {
    _rest?.cancel();
    _dropFolds(from: 0);
    _dropAbove();
  }

  int get _folded => _folds.lastOrNull?.count ?? 0;

  // Images of strokes that show the picture below are of the one that was.
  void _takeBlurred(ui.Image? blurred, Object? below) {
    _blurred = blurred;
    if (below == _blurredKey) return;
    _blurredKey = below;
    final first = _items.indexWhere(PaintItemDrawing.showsBelow);
    if (first < 0) return;
    _dropFolds(from: _folds.indexWhere((fold) => fold.count > first));
    if (_above case _Fold(:final count)
        when _items
            .skip(_items.length - count)
            .any(PaintItemDrawing.showsBelow)) {
      _dropAbove();
    }
  }

  void _paintBlurred(ui.Canvas canvas) {
    if (_blurred case final blurred?) scope.paintImage(canvas, blurred);
  }

  // Takes the new items, drops the images they made wrong, and returns how
  // many of those that may be folded were drawn before.
  int _take(List<PaintItem> items) {
    final before = _items;
    final shorter = math.min(before.length, items.length);
    var same = 0;
    while (same < shorter && _isSame(before[same], items[same])) {
      same++;
    }
    if (same == items.length && same == before.length) return _settled;

    var sameAbove = 0;
    while (sameAbove < shorter - same &&
        _isSame(
          before[before.length - 1 - sameAbove],
          items[items.length - 1 - sameAbove],
        )) {
      sameAbove++;
    }
    final isInside =
        before.length == items.length &&
        sameAbove > 0 &&
        same + sameAbove == items.length - 1;
    _items = items;
    _settled = isInside ? same : math.max(0, items.length - 1);
    _dropFolds(from: _folds.indexWhere((fold) => fold.count > same));
    _keepAbove(isInside ? sameAbove : 0);
    _rest?.cancel();
    _rest = _folded < _settled ? Timer(_raster.rest, settle) : null;
    return math.min(same, _settled);
  }

  // The same object in all but the rarest case: a recipe is changed by
  // sharing what stays.
  static bool _isSame(PaintItem a, PaintItem b) => identical(a, b) || a == b;

  // --- Folding ----------------------------------------------------------------

  // Folds the first [count] items, from the nearest image below, with the
  // checkpoints that lie between.
  void _fold(int count) {
    if (count <= _folded) return;
    final every = _raster.checkpointEvery;
    final lowest = (count - 1) ~/ every - _raster.checkpoints + 1;
    for (var mark = math.max(1, lowest) * every; mark < count; mark += every) {
      if (_raster.checkpoints > 0 && mark > _folded) _foldTo(mark);
    }
    _foldTo(count);
    // Of the images below the top, only checkpoints that are still near it.
    _folds.removeWhere((fold) {
      final isKept =
          fold.count == count ||
          _raster.checkpoints > 0 &&
              fold.count % every == 0 &&
              fold.count >= lowest * every;
      if (!isKept) fold.image.dispose();
      return !isKept;
    });
  }

  void _foldTo(int count) {
    final base = _folds.lastOrNull;
    final from = base?.count ?? 0;
    _folds.add(
      _Fold(
        count,
        _rasterize(
          _items.sublist(from, count),
          over: base?.image,
          ground: base == null ? _ground : null,
        ),
      ),
    );
  }

  ui.Image _rasterize(
    List<PaintItem> items, {
    ui.Image? over,
    PaintGround? ground,
  }) {
    _foldedItems += items.length;
    return scope.rasterize(size: scope.pixels.within(_raster.maxSide), (
      canvas,
    ) {
      ground?.paint(canvas);
      if (over != null) {
        canvas.drawImageRect(
          over,
          ui.Offset.zero &
              ui.Size(over.width.toDouble(), over.height.toDouble()),
          scope.bounds,
          // Pixel on pixel: any filter would blur it a little more each time.
          ui.Paint(),
        );
      }
      for (final item in items) {
        _drawingOf(item).paint(canvas, paintBlurred: _paintBlurred);
      }
    });
  }

  void _dropFolds({required int from}) {
    if (from < 0) return;
    for (final fold in _folds.skip(from)) {
      fold.image.dispose();
    }
    _folds.length = from;
  }

  // Keeps the last [count] items as one image, while an item under them is
  // changed. With an eraser among them that is no picture to lay over: what
  // it clears is the changing item.
  void _keepAbove(int count) {
    if (_above?.count == count) return;
    _dropAbove();
    if (count <= _raster.looseItems) return;
    final items = _items.sublist(_items.length - count);
    if (items.any(PaintItemDrawing.erases)) return;
    _above = _Fold(count, _rasterize(items));
  }

  void _dropAbove() {
    _above?.image.dispose();
    _above = null;
  }

  // --- Drawing ----------------------------------------------------------------

  PaintItemDrawing _drawingOf(PaintItem item) =>
      _drawings[item] ??= PaintItemDrawing(item);
}

/// What the items lie on: drawn by `paint`, and the same while `key` is equal.
typedef PaintGround = ({Object? key, void Function(ui.Canvas canvas) paint});

/// The first or the last [count] items, as one image.
final class _Fold {
  const _Fold(this.count, this.image);

  final int count;
  final ui.Image image;
}
