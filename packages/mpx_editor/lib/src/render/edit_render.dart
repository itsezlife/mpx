import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/edit_frame.dart';
import 'package:mpx_editor/src/render/edit_picture.dart';
import 'package:mpx_editor/src/render/edit_render_failed.dart';
import 'package:mpx_editor/src/render/edit_source.dart';
import 'package:mpx_editor/src/render/motion/frame_loop_writer.dart';
import 'package:mpx_editor/src/render/preview_motion.dart';
import 'package:mpx_editor/src/render/render_content.dart';
import 'package:mpx_editor/src/render/still_budget.dart';

/// Makes files from recipes, without a widget.
abstract final class EditRender {
  /// How many pixels of a source are held at most. A crop is cut from the
  /// whole decoded picture, so a small one of a huge photo would hold all of
  /// it; past this the photo is reduced. At 4 bytes each, about 96 MB.
  static const int maxSourcePixels = 24000000;

  /// Draws [source] with [recipe] and encodes it to [output].
  ///
  /// It runs on the root isolate, where the engine draws, with the app in the
  /// foreground; the drawing itself is on the GPU and the encoding on
  /// [encoder]'s threads. The size is the crop's within
  /// [OutputSpec.maxSide], the colours SDR sRGB. Without [OutputSpec.alpha]
  /// what is transparent goes over white, as in a still prepared unedited.
  ///
  /// The file goes to [outputPath] (see [PixelEncoder.encode]); without one
  /// the bytes come back. Its format is the spec's, or PNG where [encoder]
  /// has no such: read [RenderedStill.format].
  ///
  /// With [maxBytes] the file is no larger than that. What gives way, and only
  /// as far as it must: the quality down to 40, or in a PNG, which has none,
  /// the colours, down to 6 values a channel; then the size. A
  /// still that is too large even so fails with [EditRenderFailed.tooLarge].
  ///
  /// [onProgress] is called with a growing fraction, 1 at the end. Cancelling
  /// [cancellation] fails the render with [EditRenderFailed.cancelled] at
  /// once and leaves no file; once the encoding of the file has begun it runs
  /// to its end and the caller, who gets the result, drops it.
  ///
  /// Fails with an [EditRenderFailed], or the encoder's [PixelEncodeFailed].
  static Future<RenderedStill> still({
    required EditSource source,
    required EditRecipe recipe,
    required PixelEncoder encoder,
    OutputSpec output = const OutputSpec(),
    String? outputPath,
    int? maxBytes,
    RenderContent content = const RenderContent(),
    ValueChanged<double>? onProgress,
    CancellationToken? cancellation,
  }) async {
    final frame = EditFrame.of(recipe);
    final size = frame.pixelsFor(output);

    final loaded = await _wait(
      cancellation,
      source.load((_) => _sourcePixels(recipe.source.size, frame, size)),
      release: (loaded) => loaded.image.dispose(),
    );
    onProgress?.call(0.3);

    void check() {
      if (cancellation?.isCancelled ?? false) {
        throw const EditRenderFailed(EditRenderFailed.cancelled);
      }
    }

    final EncodedPixels encoded;
    final picture = EditPicture(
      // The recipe's size, not the file's: source space is what the recipe
      // was made in, and the picture is stretched over it.
      LoadedSource(image: loaded.image, size: recipe.source.size),
      content: content,
    );
    Future<PixelImage> draw(
      MediaDimensions size, {
      VoidCallback? onDrawn,
    }) async {
      final image = await _wait(
        cancellation,
        _draw(picture, size, output),
        release: (image) => image.dispose(),
      );
      try {
        onDrawn?.call();
        return await _wait(cancellation, PixelImage.read(image));
      } finally {
        image.dispose();
      }
    }

    try {
      picture.show(recipe);
      await _wait(cancellation, picture.settled());
      onProgress?.call(0.5);
      final pixels = await draw(size, onDrawn: () => onProgress?.call(0.6));
      check();
      // Not needed again without a limit; the encoding takes memory too.
      if (maxBytes == null) picture.dispose();
      onProgress?.call(0.7);
      encoded = await (maxBytes == null
          ? encoder.encode(
              pixels,
              format: encoder.formatFor(output.format),
              quality: output.quality,
              alpha: output.alpha,
              outputPath: outputPath,
            )
          : StillBudget(
              maxBytes: maxBytes,
              encoder: encoder,
              output: output,
            ).encode(
              pixels,
              redraw: draw,
              check: check,
              outputPath: outputPath,
            ));
    } finally {
      picture.dispose();
    }
    onProgress?.call(1);
    return RenderedStill(
      format: encoded.format,
      size: encoded.size,
      byteSize: encoded.byteSize,
      path: encoded.bytes == null ? outputPath : null,
      bytes: encoded.bytes,
    );
  }

  /// Draws [source] with [recipe] as [still] does, once for each frame of
  /// [duration] at [frameRate], with what moves at the frame of that time, and
  /// writes them to [outputPath] as a [FrameLoop], premultiplied.
  ///
  /// What moves in the recipe has every frame it should: one that the host
  /// fails to give fails the render. One frame is drawn while the one before is
  /// written, and never more are held. The file is there whole or not at all.
  static Future<FrameLoop> loop({
    required EditSource source,
    required EditRecipe recipe,
    required OutputSpec output,
    required Duration duration,
    required int frameRate,
    required String outputPath,
    RenderContent content = const RenderContent(),
    ValueChanged<double>? onProgress,
    CancellationToken? cancellation,
  }) async {
    final frame = EditFrame.of(recipe);
    final loop = FrameLoop(
      size: frame.pixelsFor(output),
      period: duration,
      frameRate: frameRate,
    );
    final loaded = await _wait(
      cancellation,
      source.load((_) => _sourcePixels(recipe.source.size, frame, loop.size)),
      release: (loaded) => loaded.image.dispose(),
    );
    final motion = PreviewMotion();
    final picture = EditPicture(
      LoadedSource(image: loaded.image, size: recipe.source.size),
      content: content,
      motion: motion,
    );
    FrameLoopWriter? writer;
    try {
      picture.show(recipe);
      await _wait(cancellation, picture.settled());
      final file = await EditRenderFailed.writing(
        () => FrameLoopWriter.open(outputPath, loop),
      );
      writer = file;
      Future<void>? writing;
      for (var index = 0; index < loop.length; index++) {
        await _wait(cancellation, motion.seek(loop.timeOf(index)));
        final image = await _wait(
          cancellation,
          // The first drawing tells what is seen, and how large.
          index == 0
              ? _draw(picture, loop.size, output, watch: motion.watch)
              : _draw(picture, loop.size, output),
          release: (image) => image.dispose(),
        );
        final PixelImage pixels;
        try {
          pixels = await _wait(cancellation, PixelImage.read(image));
        } finally {
          image.dispose();
        }
        if (writing != null) await EditRenderFailed.writing(() => writing!);
        // Its failure is seen when it is waited for.
        writing = file.add(pixels.rgba)..ignore();
        onProgress?.call((index + 1) / loop.length);
      }
      await EditRenderFailed.writing(() => writing!);
      await EditRenderFailed.writing(file.close);
      return loop;
    } on Object {
      await writer?.abort();
      rethrow;
    } finally {
      picture.dispose();
      motion.dispose();
    }
  }

  /// Draws what [recipe] lays over its picture (the paint and the entities)
  /// over nothing: the image a video's preparation takes as
  /// `PreparationEdits.overlay`. What moves is drawn too, as it is at first:
  /// leave out of [recipe] what goes as a loop.
  ///
  /// It is a PNG of the whole upright source, before the crop, [maxSide]
  /// pixels at most on its longer side. The rest is as for [still].
  static Future<RenderedStill> overlay({
    required EditRecipe recipe,
    required PixelEncoder encoder,
    String? outputPath,
    int maxSide = 2560,
    RenderContent content = const RenderContent(),
    ValueChanged<double>? onProgress,
    CancellationToken? cancellation,
  }) async {
    final size = recipe.source.size.within(maxSide);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder);
    final picture = recorder.endRecording();
    final nothing = picture.toImageSync(size.width, size.height);
    picture.dispose();
    try {
      return await still(
        source: EditSource.image(nothing, size: recipe.source.size),
        recipe: EditRecipe(
          source: recipe.source,
          paint: recipe.paint,
          entities: recipe.entities,
        ),
        encoder: encoder,
        output: OutputSpec(
          maxSide: maxSide,
          format: StillFormat.png,
          alpha: true,
        ),
        outputPath: outputPath,
        content: content,
        onProgress: onProgress,
        cancellation: cancellation,
      );
    } finally {
      nothing.dispose();
    }
  }

  // The source as large as the result shows it, so it is reduced once, by the
  // decoder, and lies one to one under a crop without a turn.
  static MediaDimensions _sourcePixels(
    MediaDimensions source,
    EditFrame frame,
    MediaDimensions size,
  ) {
    final wanted = math.min(
      1,
      math.max(size.width / frame.size.width, size.height / frame.size.height),
    );
    final held = math.sqrt(maxSourcePixels / (source.width * source.height));
    return source.scaled(math.min(wanted, held).toDouble());
  }

  // What [work] gives, or the failure as soon as the token fires: the caller
  // does not wait for a decode it gave up. A result that comes after that goes
  // to [release].
  static Future<T> _wait<T>(
    CancellationToken? cancellation,
    Future<T> work, {
    void Function(T result)? release,
  }) {
    final result = Completer<T>();
    unawaited(
      work.then<void>(
        (value) =>
            result.isCompleted ? release?.call(value) : result.complete(value),
        onError: (Object error, StackTrace stackTrace) {
          if (result.isCompleted) return;
          result.completeError(
            error is EditRenderFailed
                ? error
                : EditRenderFailed(EditRenderFailed.notDrawn, cause: error),
            stackTrace,
          );
        },
      ),
    );
    final forget = cancellation?.onCancel(() {
      if (result.isCompleted) return;
      result.completeError(const EditRenderFailed(EditRenderFailed.cancelled));
    });
    // The token can outlive the render by far, and would hold the result.
    return forget == null
        ? result.future
        : result.future.whenComplete(forget);
  }

  static Future<ui.Image> _draw(
    EditPicture picture,
    MediaDimensions size,
    OutputSpec output, {
    void Function(VoidCallback paint)? watch,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    if (!output.alpha) {
      canvas.drawColor(const ui.Color(0xFFFFFFFF), ui.BlendMode.src);
    }
    void paint() => picture.paintResult(
      canvas,
      ui.Size(size.width.toDouble(), size.height.toDouble()),
      clip: output.clip,
    );
    watch == null ? paint() : watch(paint);
    final recorded = recorder.endRecording();
    try {
      return await recorded.toImage(size.width, size.height);
    } finally {
      recorded.dispose();
    }
  }
}

/// A still made from a recipe.
@immutable
final class RenderedStill {
  /// Describes the still.
  const RenderedStill({
    required this.format,
    required this.size,
    required this.byteSize,
    this.path,
    this.bytes,
  });

  /// The format it is in.
  final StillFormat format;

  /// The pixels it has. Below what the spec asks for on a GPU whose textures
  /// are smaller than that.
  final MediaDimensions size;

  /// Its size in bytes.
  final int byteSize;

  /// The file it is in; null when it came back in [bytes].
  final String? path;

  /// The encoded still; null when it went to a file.
  final Uint8List? bytes;

  @override
  String toString() =>
      'RenderedStill(${format.name}, ${size.width} x ${size.height}, '
      '$byteSize B)';
}
