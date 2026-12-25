import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/canvas/canvas.dart';
import 'package:mpx_editor/src/crop/crop.dart';
import 'package:mpx_editor/src/render/canvas/edit_canvas_controller.dart';
import 'package:mpx_editor/src/render/edit_preview.dart';

/// The moving picture of a video on the canvas, under what its [preview]
/// draws: cropped, turned and zoomed as [controller] says, by the same matrix
/// the preview is drawn with.
///
/// Only moved while it plays or is zoomed: the surface's widget is built and
/// laid out once, at the size of the source.
class VideoLayer extends StatelessWidget {
  /// Shows the surface of [preview].
  const VideoLayer({
    required this.controller,
    required this.preview,
    required this.padding,
    required this.clip,
    super.key,
  });

  /// The canvas it lies on.
  final EditCanvasController controller;

  /// The video under edit.
  final EditPreview$Video preview;

  /// What the host's bars cover.
  final EdgeInsets padding;

  /// The shape the output is cut to, when it is cut.
  final OutputClip? clip;

  @override
  Widget build(BuildContext context) {
    final place = _Place(controller, preview, padding);
    return IgnorePointer(
      child: ClipPath(
        clipper: _ResultClipper(place, clip),
        child: Flow(
          delegate: _VideoFlow(place),
          clipBehavior: Clip.none,
          children: [Builder(builder: preview.surface.buildPicture)],
        ),
      ),
    );
  }
}

/// A finished excerpt of the video, in the place of the result on the canvas
/// of [controller], or in the [crop]'s frame. It takes no fingers.
class ExcerptLayer extends StatelessWidget {
  /// Shows [surface].
  const ExcerptLayer({
    required this.controller,
    required this.surface,
    required this.padding,
    this.crop,
    super.key,
  });

  /// The crop, while it places the picture; null has no excerpt while a tool
  /// does.
  final ValueListenable<CropScene?>? crop;

  /// The canvas it lies on.
  final EditCanvasController controller;

  /// The excerpt.
  final VideoSurface surface;

  /// What the host's bars cover.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ClipRect(
      child: CustomSingleChildLayout(
        delegate: _ExcerptPlace(controller, padding, crop),
        child: Builder(builder: surface.buildPicture),
      ),
    ),
  );
}

class _ExcerptPlace extends SingleChildLayoutDelegate {
  _ExcerptPlace(this.controller, this.padding, this.crop)
    : super(
        relayout: Listenable.merge([
          controller.view,
          controller.placement,
          crop,
        ]),
      );

  final ValueListenable<CropScene?>? crop;

  final EditCanvasController controller;
  final EdgeInsets padding;

  Rect _placeOn(Size size) => controller.placement.value == null
      ? controller.viewOn(size, padding: padding)?.result ?? Rect.zero
      : crop?.value?.frame ?? Rect.zero;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tight(_placeOn(constraints.biggest).size);

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      _placeOn(size).topLeft;

  @override
  bool shouldRelayout(_ExcerptPlace oldDelegate) =>
      oldDelegate.controller != controller ||
      oldDelegate.padding != padding ||
      oldDelegate.crop != crop;
}

/// Where the video lies on a canvas of some size.
@immutable
final class _Place {
  const _Place(this.controller, this.preview, this.padding);

  final EditCanvasController controller;
  final EditPreview$Video preview;
  final EdgeInsets padding;

  // The preview, for the crop of its recipe.
  Listenable get changes =>
      Listenable.merge([preview, controller.view, controller.placement]);

  // Null while a tool places the whole picture itself.
  CanvasView? resultOn(Size size) => controller.placement.value == null
      ? controller.viewOn(size, padding: padding)
      : null;

  // From source space; null where there is no room for it.
  Matrix4? matrixOn(Size size) =>
      switch (controller.placement.value ?? resultOn(size)?.matrix) {
        final matrix? => Matrix4.fromFloat64List(matrix),
        null => null,
      };

  @override
  bool operator ==(Object other) =>
      other is _Place &&
      other.controller == controller &&
      other.preview == preview &&
      other.padding == padding;

  @override
  int get hashCode => Object.hash(controller, preview, padding);
}

class _VideoFlow extends FlowDelegate {
  _VideoFlow(this.place) : super(repaint: place.changes);

  final _Place place;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) {
    final MediaDimensions(:width, :height) = place.preview.sourceSize;
    return BoxConstraints.tight(Size(width.toDouble(), height.toDouble()));
  }

  @override
  void paintChildren(FlowPaintingContext context) {
    if (place.matrixOn(context.size) case final matrix?) {
      context.paintChild(0, transform: matrix);
    }
  }

  @override
  bool shouldRelayout(_VideoFlow oldDelegate) =>
      oldDelegate.place.preview != place.preview;

  @override
  bool shouldRepaint(_VideoFlow oldDelegate) => oldDelegate.place != place;
}

class _ResultClipper extends CustomClipper<ui.Path> {
  _ResultClipper(this.place, this.clip) : super(reclip: place.changes);

  final _Place place;
  final OutputClip? clip;

  @override
  ui.Path getClip(Size size) {
    final canvas = Offset.zero & size;
    final result = place.resultOn(size)?.result;
    if (result == null) return ui.Path()..addRect(canvas);
    return switch (clip) {
      null => ui.Path()..addRect(result),
      OutputClip$Ellipse() => ui.Path()..addOval(result),
      OutputClip$RoundedRect(:final radius) =>
        ui.Path()..addRRect(
          RRect.fromRectAndRadius(
            result,
            Radius.circular(result.shortestSide * radius),
          ),
        ),
    };
  }

  @override
  bool shouldReclip(_ResultClipper oldClipper) =>
      oldClipper.place != place || oldClipper.clip != clip;
}
