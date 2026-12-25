import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/paint/paint.dart';
import 'package:mpx_editor/src/render/host_pictures.dart';
import 'package:mpx_editor/src/render/preview_motion.dart';
import 'package:mpx_editor/src/render/render_content.dart';

/// One tool's place in the drawing of a recipe: it takes the picture made by
/// everything below it and draws it with its own edit applied.
///
/// The steps and their order are in `RenderSteps`; each is a file of its own,
/// and nothing else in the render knows what a step does. The same steps draw
/// the preview and the still, so what a step must not do is behave by which
/// of the two it is in: only the sizes in its [RenderScope] differ.
///
/// A step belongs to one picture and lives as long as it, so it may keep what
/// is slow to make: programs, loaded pictures, intermediates (see [images]).
abstract base class RenderStep<P extends Object> {
  /// What this step reads of [recipe], or null when it has nothing to do and
  /// is left out.
  ///
  /// Return only what the step draws from: everything above is redrawn when
  /// this value changes and kept when it does not.
  P? partOf(EditRecipe recipe);

  /// Gets ready what [paint] needs and cannot make within a frame: a shader
  /// program, a file, a host's picture, a read-back.
  ///
  /// Called for each change of the part or of anything below. Returns null
  /// when all is at hand, which must be the usual case, or the preview falls
  /// behind; else a future. One runs at a time, and until it ends the picture
  /// shows the step's last state. Whatever it throws fails the still; the
  /// preview reports it and goes on without the change.
  Future<void>? prepare(P part, RenderScope scope, RenderBelow below) => null;

  /// What the step draws [part] with now that changes without the part: the
  /// frames of what plays. Null when nothing does. What is made from the picture
  /// is made again when it changes.
  Object? momentOf(P part, RenderScope scope) => null;

  /// Draws the picture with [part] applied, in source space, over all of
  /// [RenderScope.fill].
  ///
  /// The step draws what is below itself: with [RenderBelow.paint] when it
  /// only adds to it, or by sampling [RenderBelow.image].
  void paint(ui.Canvas canvas, P part, RenderScope scope, RenderBelow below);

  /// Intermediates kept between frames.
  @protected
  final RenderImages images = RenderImages();

  /// Lets go of everything the step keeps. Never called while [prepare]
  /// runs.
  @mustCallSuper
  void dispose() => images.clear();
}

/// Everything under a step, as one picture.
abstract interface class RenderBelow {
  /// Equal while the picture below is the same: the key of whatever a step
  /// derives from it.
  Object get key;

  /// Draws it, in source space.
  void paint(ui.Canvas canvas);

  /// It as pixels, [RenderScope.pixels] in size: what a shader samples.
  /// Drawn once and kept while [key] holds. Not the caller's to dispose.
  ui.Image get image;
}

/// The sizes a picture is drawn at, and where its content comes from.
final class RenderScope {
  /// Creates the scope of a picture of [sourceSize] worked on in [pixels].
  RenderScope({
    required this.sourceSize,
    required this.pixels,
    this.content = const RenderContent(),
    this.sampling = ui.FilterQuality.medium,
    PaintRaster? paintRaster,
    this.motion,
  }) : paintRaster = paintRaster ?? PaintRaster.platform;

  /// The upright size of the original: the extent of source space.
  final MediaDimensions sourceSize;

  /// The size of intermediates: the source as it was decoded for this
  /// picture. Smaller than the original in a preview and a reduced still.
  final MediaDimensions pixels;

  /// What the recipe only names.
  final RenderContent content;

  /// How the picture is reduced to the size it is seen at. Another one than
  /// the default only where it has to look as something else does that shows
  /// the same picture.
  final ui.FilterQuality sampling;

  /// How finished strokes are kept between frames.
  final PaintRaster paintRaster;

  /// What plays; null where one moment is drawn, which is the first.
  final PreviewMotion? motion;

  /// The longest side a picture that lies over this one is asked for. It does
  /// not follow the entity's scale: a pinch would wait for the host.
  static const int _maxLaidSide = 1920;

  /// The same, in a picture of this size.
  late final int laidSide = math.min(
    _maxLaidSide,
    math.max(pixels.width, pixels.height),
  );

  /// The host's pictures. The maker of the scope lets them go.
  late final HostPictures hostPictures = HostPictures(
    content,
    maxSide: laidSide,
    motion: motion,
  );

  /// How much is seen of what the cutout takes away; only a preview sets it.
  /// Every frame reads it again.
  double ghost = 0;

  /// The picture in source space.
  late final ui.Rect bounds = ui.Rect.fromLTWH(
    0,
    0,
    sourceSize.width.toDouble(),
    sourceSize.height.toDouble(),
  );

  /// The rectangle a step covers: [bounds] and a hair more. A kept rectangle
  /// may miss the picture's edge by a rounding, and would show it as a thin
  /// line. Samplers clamp, so the edge's colour goes on.
  late final ui.Rect fill = bounds.inflate(1 / 8);

  /// Intermediate pixels to a source pixel. A kernel measured in pixels
  /// multiplies by it, or it looks different at each size.
  double get scale => pixels.width / sourceSize.width;

  /// Draws [image], a whole picture of any size, over all of [fill].
  void paintImage(ui.Canvas canvas, ui.Image image) {
    final shader = ui.ImageShader(
      // In a browser a shader that is disposed disposes its image with it.
      kIsWeb ? image.clone() : image,
      ui.TileMode.clamp,
      ui.TileMode.clamp,
      Float64List(16)
        ..[0] = sourceSize.width / image.width
        ..[5] = sourceSize.height / image.height
        ..[10] = 1
        ..[15] = 1,
      filterQuality: sampling,
    );
    canvas
      ..drawRect(fill, ui.Paint()..shader = shader)
      // Draws nothing, and must stay. A canvas compares each shader with the
      // one before it; for two images that is a read of both, and with Skia
      // one made by `toImageSync` lets go of its texture on the wrong thread:
      // a crash. A paint without a shader between them leaves nothing to
      // compare. Not an empty rectangle: that one never gets to the engine.
      ..drawRect(
        const ui.Rect.fromLTWH(0, 0, 1, 1),
        ui.Paint()..color = const ui.Color(0x00000000),
      );
    shader.dispose();
  }

  /// Draws [draw], in source space, into an image of [pixels] size, or of
  /// [size]. The caller disposes it.
  ui.Image rasterize(
    void Function(ui.Canvas canvas) draw, {
    MediaDimensions? size,
  }) {
    final target = size ?? pixels;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..scale(
        target.width / sourceSize.width,
        target.height / sourceSize.height,
      );
    draw(canvas);
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(target.width, target.height);
    } finally {
      picture.dispose();
    }
  }
}

/// Images kept while what they were made from is the same.
final class RenderImages {
  final Map<Object, ({Object key, ui.Image image})> _held = {};

  /// The image in [slot] when it was made for an equal [key]; else the one
  /// [build] makes, in its place. Kept here: not the caller's to dispose.
  ui.Image of(Object slot, Object key, ui.Image Function() build) {
    final held = _held[slot];
    if (held != null && held.key == key) return held.image;
    final image = build();
    held?.image.dispose();
    _held[slot] = (key: key, image: image);
    return image;
  }

  /// Lets every image go.
  void clear() {
    for (final held in _held.values) {
      held.image.dispose();
    }
    _held.clear();
  }
}
