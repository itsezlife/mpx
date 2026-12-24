import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entity_text_painter.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/render/edit_render_failed.dart';
import 'package:mpx_editor/src/render/host_picture.dart';
import 'package:mpx_editor/src/render/motion/frame_loop_writer.dart';
import 'package:mpx_editor/src/render/motion/loop_budget.dart';
import 'package:mpx_editor/src/render/motion/motion_layers.dart';
import 'package:mpx_editor/src/render/render_content.dart';

/// A loop that has been written.
@immutable
final class WrittenLoop {
  /// Describes the loop.
  const WrittenLoop({
    required this.file,
    required this.loop,
    required this.bytes,
  });

  /// Its file.
  final RecipeAssetId file;

  /// What is in it.
  final FrameLoop loop;

  /// The length of the file.
  final int bytes;
}

/// What a loop is made from and how it is wanted: equal ones share a file.
typedef LoopKey = (HostContentKey content, FrameLoop wanted);

/// The loops of one output, each written, and where they lie.
typedef PlacedLoops = ({
  List<MovingOverlay> overlays,
  Map<LoopKey, WrittenLoop> loops,
});

/// What of a recipe moves, opened at the host to be written for an export.
///
/// An entity is in it when it says it moves, the host gives something that
/// does, and it is seen in the crop; an emoji of a text without saying so, for
/// a text knows only which picture it is. All others are the images' to hold.
final class MovingScene {
  MovingScene._(this._content, this._policy, this._opened, this.layers);

  /// Opens what moves in [recipe], or gives null when nothing does. Fails with
  /// an [EditRenderFailed] when the host has no picture for one of them.
  static Future<MovingScene?> open(
    EditRecipe recipe, {
    required RenderContent content,
    required MotionPolicy policy,
  }) async {
    final entities = recipe.entities?.entities ?? const <EditEntity>[];
    final source = recipe.source.size;
    final kept = recipe.geometry ?? GeometryPart.full(source);
    final result = TurnedBox(
      center: ui.Offset(kept.center.x, kept.center.y),
      size: ui.Size(kept.size.width, kept.size.height),
      // The picture turns under the frame, so the frame turns back.
      angle: -kept.angle.radians,
    );
    final opened = <HostContentKey, _Opened>{};
    final texts = EntityTextPainters(source, typefaces: content.typefaces);
    try {
      // What may move, in the order of the entities.
      final candidates = [
        for (final entity in entities)
          [
            for (final place in switch (entity) {
              EditEntity$Host(animated: true) => [MovingPlace.whole(entity)],
              EditEntity$Text(:final pictures) when pictures.isNotEmpty =>
                MovingPlace.inText(entity.placement, texts.of(entity)),
              _ => const <MovingPlace>[],
            })
              if (place.covers.overlaps(result)) place,
          ],
      ];
      for (final key in {
        for (final places in candidates)
          for (final place in places) place.content,
      }) {
        final picture = await content.loadEntity(key, policy.maxSide);
        if (picture is! HostPicture$Animated) {
          picture.dispose();
          continue;
        }
        // Held at once, to be let go of whatever comes next.
        final one = opened[key] = _Opened(picture);
        final first = await content.frameOf(
          picture,
          Duration.zero,
          policy.maxSide,
        );
        one.size = MediaDimensions(first.width, first.height);
        first.dispose();
        if (!one.moves(policy)) opened.remove(key)!.picture.dispose();
      }
      if (opened.isEmpty) return null;
      return MovingScene._(
        content,
        policy,
        opened,
        MotionLayers.of([
          for (final (at, entity) in entities.indexed)
            _layered(entity, [
              for (final place in candidates[at])
                if (opened.containsKey(place.content)) place,
            ], texts),
        ]),
      );
    } on Object {
      for (final one in opened.values) {
        one.picture.dispose();
      }
      rethrow;
    } finally {
      texts.dispose();
    }
  }

  static LayeredEntity _layered(
    EditEntity entity,
    List<MovingPlace> moving,
    EntityTextPainters texts,
  ) {
    final (:center, :angle, :scale) = (
      center: entity.placement.center,
      angle: entity.placement.angle,
      scale: entity.placement.scale,
    );
    final (SourceSize size, bool isGone, bool hides) = switch (entity) {
      final EditEntity$Text text => switch (texts.of(text)) {
        final painter => (
          painter.size,
          // Those that do not move are the letters' part.
          painter.hasOnlyPictures && moving.length == painter.pictures.length,
          painter.format.frame != null,
        ),
      },
      EditEntity$Host(:final baseSize) => (baseSize, moving.isNotEmpty, false),
      EditEntity$Photo(:final baseSize) => (baseSize, false, false),
    };
    return (
      entity: entity,
      still: isGone && moving.isNotEmpty
          ? null
          : TurnedBox(
              center: ui.Offset(center.x, center.y),
              size: ui.Size(size.width, size.height) * scale,
              angle: angle.radians,
            ),
      moving: moving,
      hides: hides,
    );
  }

  final RenderContent _content;
  final MotionPolicy _policy;
  final Map<HostContentKey, _Opened> _opened;

  /// What lies below, between and above.
  final MotionLayers layers;

  /// The images' content: in a text it leaves the places of what moves empty.
  late final RenderContent stills = _content.leavingOut({..._opened.keys});

  /// How long each picture is.
  Iterable<Duration> get periods =>
      _opened.values.map((one) => one.picture.duration);

  /// Writes the loops for an output [length] long, with [scale] of its pixels
  /// to a source pixel, and gives them placed, the lowest first.
  ///
  /// One file for each content, as large as its largest use. [pathFor] names a
  /// file about to be begun. Loops of [known] that would come out the same are
  /// taken instead.
  ///
  /// [onProgress] is called with a growing fraction. A cancelled
  /// [cancellation] fails it with [EditRenderFailed.cancelled]. When it fails
  /// no file of the loop it was at is there; those before it are the caller's
  /// to delete.
  Future<PlacedLoops> write({
    required double scale,
    required Duration length,
    required (RecipeAssetId, String) Function() pathFor,
    Map<LoopKey, WrittenLoop> known = const {},
    ValueChanged<double>? onProgress,
    CancellationToken? cancellation,
  }) async {
    final wanted = <HostContentKey, FrameLoop>{};
    for (final MapEntry(:key, value: one) in _opened.entries) {
      final largest = layers.moving
          .where((place) => place.content == key)
          .map((place) => one.fittedTo(place).longestSide)
          .reduce(math.max);
      wanted[key] = one.loopWithin(
        math.min(_policy.maxSide, (largest * scale).ceil()),
        length,
        _policy,
      );
    }
    final budget = LoopBudget<HostContentKey>(_policy.maxBytes, {
      for (final MapEntry(:key, :value) in wanted.entries)
        key: math.max(value.size.width, value.size.height),
    });
    final total = wanted.values.fold(0, (sum, loop) => sum + loop.length);
    final written = <HostContentKey, WrittenLoop>{};
    var frames = 0;
    var told = 0.0;
    void onFrame() {
      frames++;
      // Frames made again are not foreseen: they wait at what was told.
      final fraction = math.min(1, frames / total).toDouble();
      if (fraction > told) onProgress?.call(told = fraction);
    }

    for (var turn = budget.next; turn != null; turn = budget.next) {
      final key = turn.loop;
      final loop = wanted[key]!;
      if (known[(key, loop)] case final same? when same.bytes <= turn.allowed) {
        budget.written(turn, same.bytes);
        written[key] = same;
        continue;
      }
      if (turn.side == 0) {
        throw const EditRenderFailed(EditRenderFailed.tooLarge);
      }
      final (file, path) = pathFor();
      final made = _opened[key]!.loopWithin(turn.side, length, _policy);
      final bytes = await _write(
        _opened[key]!.picture,
        made,
        path,
        allowed: turn.allowed,
        onFrame: onFrame,
        cancellation: cancellation,
      );
      if (bytes > turn.allowed) {
        budget.tooLarge(turn, bytes);
        continue;
      }
      budget.written(turn, bytes);
      written[key] = WrittenLoop(file: file, loop: made, bytes: bytes);
    }

    return (
      overlays: [
        for (final place in layers.moving)
          if (written[place.content] case final loop?)
            MovingOverlay(
              loop: loop.file,
              period: loop.loop.period,
              frameRate: loop.loop.frameRate,
              center: place.center,
              size: switch (_opened[place.content]!.fittedTo(place)) {
                ui.Size(:final width, :final height) => SourceSize(
                  width,
                  height,
                ),
              },
              angle: place.angle,
              mirrored: place.mirrored,
            ),
      ],
      loops: {
        for (final MapEntry(:key, :value) in written.entries)
          (key, wanted[key]!): value,
      },
    );
  }

  // The length of the file; or, without a file, what it would have been about
  // when that is more than [allowed]. One frame is made while the one before
  // is packed, and never more: a loop is a hundred of a megabyte each.
  Future<int> _write(
    HostPicture$Animated picture,
    FrameLoop loop,
    String path, {
    required int allowed,
    required VoidCallback onFrame,
    required CancellationToken? cancellation,
  }) async {
    final writer = await _filed(() => FrameLoopWriter.open(path, loop));
    try {
      Future<void>? packing;
      for (var index = 0; index < loop.length; index++) {
        if (cancellation?.isCancelled ?? false) {
          throw const EditRenderFailed(EditRenderFailed.cancelled);
        }
        final pixels = await _pixels(picture, loop, index);
        if (packing != null) await _filed(() => packing!);
        final estimate = index == 0 ? 0 : writer.bytes ~/ index * loop.length;
        // The first frames may be unlike the rest: an estimate counts once a
        // quarter is there.
        if (writer.bytes > allowed ||
            index * 4 >= loop.length && estimate > allowed) {
          await writer.abort();
          return math.max(estimate, writer.bytes);
        }
        // Its failure is seen above, or below, when it is waited for.
        packing = writer.add(pixels)..ignore();
        onFrame();
      }
      await _filed(() => packing!);
      if (writer.bytes > allowed) {
        await writer.abort();
        return writer.bytes;
      }
      await _filed(writer.close);
      return writer.bytes;
    } on Object {
      await writer.abort();
      rethrow;
    }
  }

  static Future<T> _filed<T>(Future<T> Function() write) async {
    try {
      return await write();
    } on Object catch (error, stackTrace) {
      Error.throwWithStackTrace(
        EditRenderFailed(EditRenderFailed.notWritten, cause: error),
        stackTrace,
      );
    }
  }

  // The host's frame at the size of [loop]: as it is when it has that, else
  // drawn over it.
  Future<Uint8List> _pixels(
    HostPicture$Animated picture,
    FrameLoop loop,
    int index,
  ) async {
    final MediaDimensions(:width, :height) = loop.size;
    var image = await _content.frameOf(
      picture,
      loop.timeOf(index),
      math.max(width, height),
    );
    try {
      if (image.width != width || image.height != height) {
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder).drawImageRect(
          image,
          ui.Rect.fromLTWH(
            0,
            0,
            image.width.toDouble(),
            image.height.toDouble(),
          ),
          ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
          ui.Paint()..filterQuality = ui.FilterQuality.medium,
        );
        final drawn = recorder.endRecording();
        final fitted = drawn.toImageSync(width, height);
        drawn.dispose();
        image.dispose();
        image = fitted;
      }
      return (await PixelImage.read(image)).rgba;
    } on EditRenderFailed {
      rethrow;
    } on Object catch (error, stackTrace) {
      Error.throwWithStackTrace(
        EditRenderFailed(EditRenderFailed.notDrawn, cause: error),
        stackTrace,
      );
    } finally {
      image.dispose();
    }
  }

  /// Lets go of the host's pictures.
  void dispose() {
    for (final one in _opened.values) {
      one.picture.dispose();
    }
    _opened.clear();
  }
}

/// One of the host's pictures, and the size its frames come in.
final class _Opened {
  _Opened(this.picture);

  final HostPicture$Animated picture;
  late final MediaDimensions size;

  bool moves(MotionPolicy policy) =>
      picture.duration > Duration.zero &&
      loopWithin(1, picture.duration, policy).length > 1;

  /// Its loop for an output [length] long: never longer than that, for what
  /// comes after is not seen.
  FrameLoop loopWithin(int side, Duration length, MotionPolicy policy) =>
      FrameLoop(
        size: size.within(math.max(1, side)),
        period: picture.duration < length ? picture.duration : length,
        frameRate: picture.rateWithin(policy.maxFrameRate),
      );

  /// The size it is seen in at [place], in source pixels: fitted into the box
  /// in its own shape, as a still is.
  ui.Size fittedTo(MovingPlace place) {
    final MovingPlace(:box) = place;
    final factor = math.min(box.width / size.width, box.height / size.height);
    return ui.Size(size.width * factor, size.height * factor);
  }
}
