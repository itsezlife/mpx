import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/paint/paint.dart';
import 'package:mpx_editor/src/render/edit_frame.dart';
import 'package:mpx_editor/src/render/edit_source.dart';
import 'package:mpx_editor/src/render/preview_motion.dart';
import 'package:mpx_editor/src/render/render_content.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';
import 'package:mpx_editor/src/render/steps/render_steps.dart';

/// One source drawn with a recipe: what the preview and the still both are.
///
/// It runs the steps in their order, each over the ones below, and knows none
/// of them. The preview keeps one and shows recipe after recipe on it; the
/// still makes one at its own size, shows one recipe and draws it once.
final class EditPicture {
  /// Creates the picture over [source], whose image it takes over.
  /// Intermediates are of [pixels], the image's own size when null.
  /// [onChanged] is called when a step that needed time has what it needs, or
  /// failed. What the host has moving plays with [motion], and shows its first
  /// frame without.
  EditPicture(
    LoadedSource source, {
    MediaDimensions? pixels,
    RenderContent content = const RenderContent(),
    ui.FilterQuality sampling = ui.FilterQuality.medium,
    PaintRaster? paintRaster,
    PreviewMotion? motion,
    List<RenderStep<Object>>? steps,
    this.onChanged,
  }) : _source = source.image,
       _slots = [
         for (final step in steps ?? RenderSteps.create()) _StepSlot(step),
       ],
       scope = RenderScope(
         sourceSize: source.size,
         pixels:
             pixels ?? MediaDimensions(source.image.width, source.image.height),
         content: content,
         sampling: sampling,
         paintRaster: paintRaster,
         motion: motion,
       );

  /// The sizes it is drawn at.
  final RenderScope scope;

  /// Called when what it draws changed after [show] returned.
  final VoidCallback? onChanged;

  final ui.Image _source;
  final List<_StepSlot> _slots;
  EditRecipe? _recipe;
  Completer<void>? _settling;
  bool _disposed = false;

  /// Whether no step is still getting ready.
  bool get isSettled => !_slots.any((slot) => slot.busy);

  /// Why an edit of the shown recipe is not drawn; null when all are.
  Object? get failure =>
      _slots.map((slot) => slot.failure).nonNulls.firstOrNull?.error;

  /// Draws [recipe] from now on. A step that needs time shows its last state
  /// until it has what it needs.
  void show(EditRecipe recipe) {
    _recipe = recipe;
    _prepareFrom(0);
    _dropUnused();
  }

  /// Completes when every step is ready; fails when one could not get there.
  Future<void> settled() async {
    if (!isSettled) await (_settling ??= Completer<void>()).future;
    for (final slot in _slots) {
      if (slot.failure case (:final error, :final stackTrace, part: _)) {
        Error.throwWithStackTrace(error, stackTrace);
      }
    }
  }

  /// The source as pixels, without any edit.
  Future<PixelImage> readSource() => PixelImage.read(_source);

  /// Draws the whole picture in source space, before the crop.
  void paintSource(ui.Canvas canvas) => _paint(canvas, _slots.length);

  /// Draws the result, cut to [clip], into a rectangle of [size] at the
  /// origin.
  void paintResult(ui.Canvas canvas, ui.Size size, {OutputClip? clip}) {
    final rect = ui.Offset.zero & size;
    canvas
      ..save()
      ..clipRect(rect);
    switch (clip) {
      case null:
        break;
      case OutputClip$Ellipse():
        canvas.clipPath(ui.Path()..addOval(rect));
      case OutputClip$RoundedRect(:final radius):
        canvas.clipRRect(
          ui.RRect.fromRectAndRadius(
            rect,
            ui.Radius.circular(size.shortestSide * radius),
          ),
        );
    }
    EditFrame(scope.sourceSize, _recipe?.geometry).apply(canvas, size);
    paintSource(canvas);
    canvas.restore();
  }

  /// Lets the source and everything made from it go.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _source.dispose();
    scope.hostPictures.dispose();
    for (final slot in _slots) {
      slot.dropImage();
      // One that is getting ready is let go when it is done: it may be about
      // to keep something.
      if (!slot.busy) slot.step.dispose();
    }
    _settle();
  }

  // --- Getting ready ---

  void _prepareFrom(int first) {
    final recipe = _recipe!;
    for (var index = first; index < _slots.length; index++) {
      final slot = _slots[index];
      final part = slot.step.partOf(recipe);
      if (part == null) {
        slot
          ..shown = null
          ..failure = null;
      }
      if (slot.busy) {
        // One at a time: it looks again at what is wanted when it ends, so
        // the last value is never lost, however fast they come.
        slot.stale = true;
      } else if (part != null) {
        _prepare(index, part);
      }
    }
  }

  void _prepare(int index, Object part) {
    final slot = _slots[index];
    // It would fail again, and may ask the host again, at each move of a
    // slider somewhere else.
    if (slot.failure?.part == part) return;
    final Future<void>? pending;
    try {
      pending = slot.step.prepare(part, scope, _StepsBelow(this, index));
    } on Object catch (error, stackTrace) {
      slot.failure = (error: error, stackTrace: stackTrace, part: part);
      return;
    }
    if (pending == null) {
      slot
        ..shown = part
        ..failure = null;
      return;
    }
    slot.busy = true;
    unawaited(
      pending.then<void>(
        (_) => _prepared(index, part, null),
        onError: (Object error, StackTrace stackTrace) => _prepared(
          index,
          part,
          (error: error, stackTrace: stackTrace, part: part),
        ),
      ),
    );
  }

  void _prepared(int index, Object part, _StepFailure? failure) {
    final slot = _slots[index]..busy = false;
    if (_disposed) return slot.step.dispose();
    final wanted = slot.step.partOf(_recipe!);
    if (wanted != null) {
      slot.failure = failure;
      if (failure == null) {
        slot
          ..shown = part
          // The part may be the one shown before, over a new picture below.
          ..revision += 1;
      }
    }
    final stale = slot.stale;
    slot.stale = false;
    if (stale && wanted != null) _prepare(index, wanted);
    _prepareFrom(index + 1);
    _dropUnused();
    if (isSettled) _settle();
    onChanged?.call();
  }

  void _settle() {
    _settling?.complete();
    _settling = null;
  }

  // --- Drawing ---

  // The topmost step under [end] that draws something, or -1 when the
  // untouched source is all there is.
  int _top(int end) {
    var index = end - 1;
    while (index >= 0 && _slots[index].shown == null) {
      index--;
    }
    return index;
  }

  void _paint(ui.Canvas canvas, int end) {
    final index = _top(end);
    if (index < 0) return scope.paintImage(canvas, _source);
    final slot = _slots[index];
    slot.step.paint(canvas, slot.shown!, scope, _StepsBelow(this, index));
  }

  Object _key(int end) => _PictureKey([
    for (final slot in _slots.take(end))
      if (slot.shown case final shown?)
        (slot.step, shown, slot.revision, slot.step.momentOf(shown, scope)),
  ]);

  ui.Image _image(int end) {
    final index = _top(end);
    if (index < 0) return _source;
    final slot = _slots[index];
    final key = _key(end);
    if (slot.image case final image? when slot.imageKey == key) return image;
    final image = scope.rasterize((canvas) => _paint(canvas, end));
    slot
      ..dropImage()
      ..image = image
      ..imageKey = key;
    return image;
  }

  // An image of a step with nothing above it is read by nobody.
  void _dropUnused() {
    final top = _top(_slots.length);
    for (final (index, slot) in _slots.indexed) {
      if (slot.shown == null || index == top) slot.dropImage();
    }
  }
}

typedef _StepFailure = ({Object error, StackTrace stackTrace, Object part});

final class _StepSlot {
  _StepSlot(this.step);

  final RenderStep<Object> step;

  // The part it draws; behind the recipe's while it gets ready.
  Object? shown;
  int revision = 0;

  bool busy = false;
  bool stale = false;
  _StepFailure? failure;

  // The picture up to and with this step, for a step above that samples it.
  ui.Image? image;
  Object? imageKey;

  void dropImage() {
    image?.dispose();
    image = null;
    imageKey = null;
  }
}

final class _StepsBelow implements RenderBelow {
  const _StepsBelow(this._picture, this._end);

  final EditPicture _picture;
  final int _end;

  @override
  Object get key => _picture._key(_end);

  @override
  void paint(ui.Canvas canvas) => _picture._paint(canvas, _end);

  @override
  ui.Image get image => _picture._image(_end);
}

@immutable
final class _PictureKey {
  const _PictureKey(this._layers);

  final List<Object> _layers;

  @override
  bool operator ==(Object other) =>
      other is _PictureKey && listEquals(other._layers, _layers);

  @override
  int get hashCode => Object.hashAll(_layers);
}
