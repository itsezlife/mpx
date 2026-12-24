import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/edit/frame_loop.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/pipeline/cancellation_token.dart';
import 'package:mpx_core/src/pixels/animation_encoder.dart';
import 'package:mpx_core/src/pixels/pixel_image.dart';

/// What a [FakeAnimationEncoder] was asked.
typedef FakeAnimationRequest = ({
  String loopPath,
  AnimationSpec spec,
  String outputPath,
});

/// An [AnimationEncoder] for tests: it writes a form of its own that [decode]
/// reads back, coarser the smaller the file must be, and records every request.
///
/// It touches files only through the two functions it is given, so it works
/// over a map as well as over a directory.
final class FakeAnimationEncoder implements AnimationEncoder {
  /// Creates the encoder. [read] gives the bytes of a file, null when there is
  /// none; [write] makes one.
  FakeAnimationEncoder({
    required this.read,
    required this.write,
    this.isAvailable = true,
  });

  /// Reads a file.
  final Uint8List? Function(String path) read;

  /// Writes a file.
  final void Function(String path, Uint8List bytes) write;

  @override
  final bool isAvailable;

  /// Every request, oldest first.
  final List<FakeAnimationRequest> requests = [];

  /// Fails the next requests with this, while it is set.
  AnimationEncodeFailed? failure;

  /// Whether requests wait for [answerHeld], or to be cancelled.
  bool hold = false;

  final List<Completer<void>> _held = [];

  /// Answers every held request.
  void answerHeld() {
    final held = List.of(_held);
    _held.clear();
    for (final request in held) {
      if (!request.isCompleted) request.complete();
    }
  }

  // Cells along a side, the finest first.
  static const List<int> _grids = [16, 8, 4, 2];
  static const int _head = 24;

  @override
  Future<EncodedAnimation> encodeAnimation(
    String loopPath, {
    required AnimationSpec spec,
    required String outputPath,
    ValueChanged<double>? onProgress,
    CancellationToken? cancellation,
  }) async {
    requests.add((loopPath: loopPath, spec: spec, outputPath: outputPath));
    if (!isAvailable) {
      throw const AnimationEncodeFailed(AnimationEncodeFailed.unavailable);
    }
    if (hold) {
      final gate = Completer<void>();
      _held.add(gate);
      cancellation?.onCancel(() {
        if (!gate.isCompleted) gate.complete();
      });
      await gate.future;
    }
    if (failure case final failure?) throw failure;

    final FrameLoop loop;
    final frames = <PixelImage>[];
    try {
      final file = FrameLoopFile.read(read(loopPath) ?? Uint8List(0));
      loop = file.loop;
      for (var i = 0; i < spec.length; i++) {
        await Future<void>.delayed(Duration.zero);
        if (cancellation?.isCancelled ?? false) {
          throw const AnimationEncodeFailed(AnimationEncodeFailed.cancelled);
        }
        frames.add(
          PixelImage(
            size: loop.size,
            rgba: file.pixelsOf(loop.frameAt(spec.timeOf(i))),
          ),
        );
        onProgress?.call((i + 1) / spec.length);
      }
    } on FormatException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        AnimationEncodeFailed(
          AnimationEncodeFailed.unreadableLoop,
          cause: error,
        ),
        stackTrace,
      );
    }
    final limit = spec.maxBytes;
    for (final grid in _grids) {
      final length = _head + frames.length * grid * grid * 4;
      if (limit != null && length > limit) continue;
      write(outputPath, _write(spec, loop.size, frames, grid));
      return EncodedAnimation(
        format: AnimationFormat.webm,
        size: loop.size,
        duration: spec.duration,
        frameRate: spec.frameRate,
        byteSize: length,
      );
    }
    throw const AnimationEncodeFailed(AnimationEncodeFailed.tooLarge);
  }

  static Uint8List _write(
    AnimationSpec spec,
    MediaDimensions size,
    List<PixelImage> frames,
    int grid,
  ) {
    final bytes = Uint8List(_head + frames.length * grid * grid * 4);
    ByteData.sublistView(bytes)
      ..setUint32(0, size.width)
      ..setUint32(4, size.height)
      ..setUint32(8, spec.frameRate)
      ..setUint32(12, spec.duration.inMicroseconds)
      ..setUint32(16, frames.length)
      ..setUint32(20, grid);
    var at = _head;
    for (final frame in frames) {
      for (var cell = 0; cell < grid * grid; cell++) {
        final x = (cell % grid * 2 + 1) * size.width ~/ (grid * 2);
        final y = (cell ~/ grid * 2 + 1) * size.height ~/ (grid * 2);
        bytes.setRange(at, at + 4, frame.rgba, (y * size.width + x) * 4);
        at += 4;
      }
    }
    return bytes;
  }

  /// The frames of an animation this fake encoded, with their times.
  static List<(Duration, PixelImage)> decode(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final size = MediaDimensions(data.getUint32(0), data.getUint32(4));
    final spec = AnimationSpec(
      duration: Duration(microseconds: data.getUint32(12)),
      frameRate: data.getUint32(8),
    );
    final grid = data.getUint32(20);
    return [
      for (var i = 0; i < data.getUint32(16); i++)
        (
          spec.timeOf(i),
          PixelImage(
            size: size,
            rgba: Uint8List.fromList([
              for (var y = 0; y < size.height; y++)
                for (var x = 0; x < size.width; x++)
                  for (var channel = 0; channel < 4; channel++)
                    bytes[_head +
                        (i * grid * grid +
                                y * grid ~/ size.height * grid +
                                x * grid ~/ size.width) *
                            4 +
                        channel],
            ]),
          ),
        ),
    ];
  }
}
